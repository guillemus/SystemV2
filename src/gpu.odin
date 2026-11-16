package systemv2

import "core:fmt"
import "core:image"
import "core:image/png"
import "core:mem"
import "core:slice"
import sdl "vendor:sdl3"

// The GPU side, on SDL3's GPU API (Metal on macOS). A frame is one command
// buffer: upload the atlas rows that changed, then draw every queued 2D vertex
// into the window. A hidden window, or a frame to save, draws into an
// offscreen target instead, so a scripted run saves the very pixels a person
// would see.

Texture :: struct {
	gpu:    ^sdl.GPUTexture,
	width:  i32,
	height: i32,
}

Gpu :: struct {
	dev:        ^sdl.GPUDevice,
	format:     sdl.GPUTextureFormat,
	pipe:       ^sdl.GPUGraphicsPipeline,
	vbuf:       ^sdl.GPUBuffer,
	vcap:       u32,
	upload:     ^sdl.GPUTransferBuffer,
	upload_cap: u32,
	target:     ^sdl.GPUTexture,
	size:       [2]u32,
	white:      Texture,
	linear:     ^sdl.GPUSampler,
	pending:    [dynamic]Pending_Upload,
	shot:       string, // save the next frame here
	// With no swapchain to wait on, as in a hidden window, a frame waits for
	// the one before; otherwise SDL keeps cycling in new buffers for frames
	// still in flight, and holds on to them all.
	fence:      ^sdl.GPUFence,
}

Pending_Upload :: struct {
	tex:    ^sdl.GPUTexture,
	x, y:   u32,
	w, h:   u32,
	pixels: []u8, // owned, freed once uploaded
}

gpu: Gpu

gpu_init :: proc() {
	gpu.dev = sdl.CreateGPUDevice({.MSL}, false, nil)
	if gpu.dev == nil do die("SDL_CreateGPUDevice")
	if !sdl.ClaimWindowForGPUDevice(gpu.dev, plat.window) do die("SDL_ClaimWindowForGPUDevice")
	_ = sdl.SetGPUSwapchainParameters(gpu.dev, plat.window, .SDR, .VSYNC)
	gpu.format = sdl.GetGPUSwapchainTextureFormat(gpu.dev, plat.window)

	gpu.linear = sdl.CreateGPUSampler(
		gpu.dev,
		{
			min_filter = .LINEAR,
			mag_filter = .LINEAR,
			mipmap_mode = .NEAREST,
			address_mode_u = .CLAMP_TO_EDGE,
			address_mode_v = .CLAMP_TO_EDGE,
			address_mode_w = .CLAMP_TO_EDGE,
		},
	)

	white := [4]u8{255, 255, 255, 255}
	gpu.white = texture_make(1, 1, white[:])

	vs := shader("vs2d", .VERTEX, 0, 1)
	fs := shader("fs2d", .FRAGMENT, 1, 1)

	vb := []sdl.GPUVertexBufferDescription{{slot = 0, pitch = size_of(Vertex), input_rate = .VERTEX}}
	attrs := []sdl.GPUVertexAttribute {
		{0, 0, .FLOAT2, u32(offset_of(Vertex, pos))},
		{1, 0, .FLOAT2, u32(offset_of(Vertex, uv))},
		{2, 0, .UBYTE4_NORM, u32(offset_of(Vertex, color))},
		{3, 0, .FLOAT2, u32(offset_of(Vertex, local))},
		{4, 0, .FLOAT4, u32(offset_of(Vertex, shape))},
		{5, 0, .FLOAT4, u32(offset_of(Vertex, mode))},
	}
	blend := sdl.GPUColorTargetBlendState {
		src_color_blendfactor = .SRC_ALPHA,
		dst_color_blendfactor = .ONE_MINUS_SRC_ALPHA,
		color_blend_op        = .ADD,
		src_alpha_blendfactor = .ONE,
		dst_alpha_blendfactor = .ONE_MINUS_SRC_ALPHA,
		alpha_blend_op        = .ADD,
		enable_blend          = true,
	}
	ct := []sdl.GPUColorTargetDescription{{format = gpu.format, blend_state = blend}}

	gpu.pipe = sdl.CreateGPUGraphicsPipeline(
		gpu.dev,
		{
			vertex_shader = vs,
			fragment_shader = fs,
			vertex_input_state = {raw_data(vb), u32(len(vb)), raw_data(attrs), u32(len(attrs))},
			primitive_type = .TRIANGLELIST,
			target_info = {color_target_descriptions = raw_data(ct), num_color_targets = 1},
		},
	)
	if gpu.pipe == nil do die("SDL_CreateGPUGraphicsPipeline")
	sdl.ReleaseGPUShader(gpu.dev, vs)
	sdl.ReleaseGPUShader(gpu.dev, fs)
}

shader :: proc(entry: cstring, stage: sdl.GPUShaderStage, samplers, uniforms: u32) -> ^sdl.GPUShader {
	s := sdl.CreateGPUShader(
		gpu.dev,
		{
			code_size = len(MSL),
			code = raw_data(string(MSL)),
			entrypoint = entry,
			format = {.MSL},
			stage = stage,
			num_samplers = samplers,
			num_uniform_buffers = uniforms,
		},
	)
	if s == nil do die(fmt.tprintf("shader %s", entry))
	return s
}

// texture_make makes a texture; its pixels reach the GPU with the next frame,
// before anything draws with it.
texture_make :: proc(w, h: i32, pixels: []u8, format := sdl.GPUTextureFormat.R8G8B8A8_UNORM) -> Texture {
	t := Texture {
		gpu = sdl.CreateGPUTexture(
			gpu.dev,
			{
				type = .D2,
				format = format,
				usage = {.SAMPLER},
				width = u32(w),
				height = u32(h),
				layer_count_or_depth = 1,
				num_levels = 1,
			},
		),
		width = w,
		height = h,
	}
	if t.gpu == nil do die("SDL_CreateGPUTexture")
	if pixels != nil do texture_update(t, 0, 0, w, h, pixels)
	return t
}

// texture_update queues a rectangle of pixels, packed tightly, for upload.
texture_update :: proc(t: Texture, x, y, w, h: i32, pixels: []u8) {
	append(&gpu.pending, Pending_Upload{t.gpu, u32(x), u32(y), u32(w), u32(h), slice.clone(pixels)})
}

texture_free :: proc(t: Texture) {
	sdl.ReleaseGPUTexture(gpu.dev, t.gpu)
}

@(private = "file")
target_for :: proc(w, h: u32) {
	if gpu.size == {w, h} && gpu.target != nil do return
	if gpu.target != nil do sdl.ReleaseGPUTexture(gpu.dev, gpu.target)
	gpu.size = {w, h}
	gpu.target = sdl.CreateGPUTexture(
		gpu.dev,
		{
			type = .D2,
			format = gpu.format,
			usage = {.COLOR_TARGET, .SAMPLER},
			width = w,
			height = h,
			layer_count_or_depth = 1,
			num_levels = 1,
		},
	)
}

// gpu_frame draws everything queued this frame and shows it.
gpu_frame :: proc(clear_color: Color) {
	if gpu.fence != nil {
		_ = sdl.WaitForGPUFences(gpu.dev, true, &gpu.fence, 1)
		sdl.ReleaseGPUFence(gpu.dev, gpu.fence)
		gpu.fence = nil
	}
	cb := sdl.AcquireGPUCommandBuffer(gpu.dev)
	if cb == nil do die("SDL_AcquireGPUCommandBuffer")

	swap: ^sdl.GPUTexture
	sw, sh: u32
	if !plat.hidden do _ = sdl.WaitAndAcquireGPUSwapchainTexture(cb, plat.window, &swap, &sw, &sh)
	if swap == nil {
		sw = u32(plat.w * plat.density + 0.5)
		sh = u32(plat.h * plat.density + 0.5)
	}
	offscreen := swap == nil || gpu.shot != ""
	if offscreen do target_for(sw, sh)

	// Uploads: textures, then the vertices, through one transfer buffer.
	vbytes := u32(len(batch.verts) * size_of(Vertex))
	need := vbytes
	for p in gpu.pending do need += u32(len(p.pixels))
	if need > 0 {
		if need > gpu.upload_cap {
			if gpu.upload != nil do sdl.ReleaseGPUTransferBuffer(gpu.dev, gpu.upload)
			gpu.upload_cap = max(need, gpu.upload_cap * 2, 1 << 20)
			gpu.upload = sdl.CreateGPUTransferBuffer(gpu.dev, {usage = .UPLOAD, size = gpu.upload_cap})
		}
		if vbytes > gpu.vcap {
			if gpu.vbuf != nil do sdl.ReleaseGPUBuffer(gpu.dev, gpu.vbuf)
			gpu.vcap = max(vbytes, gpu.vcap * 2, 256 * 1024)
			gpu.vbuf = sdl.CreateGPUBuffer(gpu.dev, {usage = {.VERTEX}, size = gpu.vcap})
		}

		mapped := ([^]u8)(sdl.MapGPUTransferBuffer(gpu.dev, gpu.upload, true))
		at: u32 = 0
		if vbytes > 0 do mem.copy(mapped, raw_data(batch.verts), int(vbytes))
		at = vbytes
		for p in gpu.pending {
			mem.copy(mapped[at:], raw_data(p.pixels), len(p.pixels))
			at += u32(len(p.pixels))
		}
		sdl.UnmapGPUTransferBuffer(gpu.dev, gpu.upload)

		cp := sdl.BeginGPUCopyPass(cb)
		if vbytes > 0 do sdl.UploadToGPUBuffer(cp, {gpu.upload, 0}, {gpu.vbuf, 0, vbytes}, true)
		at = vbytes
		for p in gpu.pending {
			sdl.UploadToGPUTexture(
				cp,
				{transfer_buffer = gpu.upload, offset = at, pixels_per_row = p.w, rows_per_layer = p.h},
				{texture = p.tex, x = p.x, y = p.y, w = p.w, h = p.h, d = 1},
				false,
			)
			at += u32(len(p.pixels))
		}
		sdl.EndGPUCopyPass(cp)
		for p in gpu.pending do delete(p.pixels)
		clear(&gpu.pending)
	}

	ct := sdl.GPUColorTargetInfo {
		texture     = offscreen ? gpu.target : swap,
		load_op     = .CLEAR,
		store_op    = .STORE,
		clear_color = {f32(clear_color.r) / 255, f32(clear_color.g) / 255, f32(clear_color.b) / 255, 1},
	}
	rp := sdl.BeginGPURenderPass(cb, &ct, 1, nil)
	if len(batch.verts) > 0 {
		sdl.BindGPUGraphicsPipeline(rp, gpu.pipe)
		vb := sdl.GPUBufferBinding{gpu.vbuf, 0}
		sdl.BindGPUVertexBuffers(rp, 0, &vb, 1)
		screen := [4]f32{plat.w, plat.h, plat.density, 0}
		sdl.PushGPUVertexUniformData(cb, 0, &screen, size_of(screen))

		full := sdl.Rect{0, 0, i32(sw), i32(sh)}
		d := plat.density
		for c in batch.cmds {
			if c.count == 0 do continue
			sc := full
			if c.clip != {} {
				x0 := clamp(i32(c.clip.x * d + 0.5), 0, i32(sw))
				y0 := clamp(i32(c.clip.y * d + 0.5), 0, i32(sh))
				x1 := clamp(i32((c.clip.x + c.clip.width) * d + 0.5), x0, i32(sw))
				y1 := clamp(i32((c.clip.y + c.clip.height) * d + 0.5), y0, i32(sh))
				sc = {x0, y0, x1 - x0, y1 - y0}
				if sc.w == 0 || sc.h == 0 do continue
			}
			// A turned command clips in the shader, in its own unturned frame.
			cu := [12]f32{0, 0, -1, 0, 0, 0, 0, 1, d, 0, 0, 0}
			if c.turn != {} {
				if c.clip != {} do cu = {c.clip.x, c.clip.y, c.clip.width, c.clip.height, c.turn.x, c.turn.y, c.turn.z, c.turn.w, d, 0, 0, 0}
				sc = full
			}
			sdl.PushGPUFragmentUniformData(cb, 0, &cu, size_of(cu))
			sdl.SetGPUScissor(rp, sc)
			tex := c.tex != nil ? c.tex : gpu.white.gpu
			sb := sdl.GPUTextureSamplerBinding{tex, gpu.linear}
			sdl.BindGPUFragmentSamplers(rp, 0, &sb, 1)
			sdl.DrawGPUPrimitives(rp, c.count, 1, c.first, 0)
		}
	}
	sdl.EndGPURenderPass(rp)

	if offscreen && swap != nil {
		sdl.BlitGPUTexture(
			cb,
			{
				source = {texture = gpu.target, w = sw, h = sh},
				destination = {texture = swap, w = sw, h = sh},
				load_op = .DONT_CARE,
			},
		)
	}

	shot := gpu.shot
	gpu.shot = ""
	if shot == "" {
		if swap == nil do gpu.fence = sdl.SubmitGPUCommandBufferAndAcquireFence(cb)
		else do _ = sdl.SubmitGPUCommandBuffer(cb)
		return
	}

	size := sw * sh * 4
	tb := sdl.CreateGPUTransferBuffer(gpu.dev, {usage = .DOWNLOAD, size = size})
	cp := sdl.BeginGPUCopyPass(cb)
	sdl.DownloadFromGPUTexture(cp, {texture = gpu.target, w = sw, h = sh, d = 1}, {tb, 0, sw, sh})
	sdl.EndGPUCopyPass(cp)
	fence := sdl.SubmitGPUCommandBufferAndAcquireFence(cb)
	_ = sdl.WaitForGPUFences(gpu.dev, true, &fence, 1)
	sdl.ReleaseGPUFence(gpu.dev, fence)

	px := ([^]u8)(sdl.MapGPUTransferBuffer(gpu.dev, tb, false))
	if gpu.format == .B8G8R8A8_UNORM {
		for i := u32(0); i < size; i += 4 do px[i], px[i + 2] = px[i + 2], px[i]
	}
	for i := u32(3); i < size; i += 4 do px[i] = 255
	img := image.Image {
		width    = int(sw),
		height   = int(sh),
		channels = 4,
		depth    = 8,
	}
	img.pixels = slice.into_dynamic(px[:size])
	non_zero_resize(&img.pixels, int(size))
	if err := png.save(shot, &img); err != nil do fmt.eprintln("systemv2: can't save", shot, err)
	sdl.UnmapGPUTransferBuffer(gpu.dev, tb)
	sdl.ReleaseGPUTransferBuffer(gpu.dev, tb)
	if swap != nil {
		sdl.ReleaseGPUTexture(gpu.dev, gpu.target)
		gpu.target = nil
	}
}

// One shader draws everything. mode.x picks how a fragment is coloured:
// 0 a texture's coverage tinted by the colour (icons, solids; textures hold
// coverage alone, so a full-colour image would need a kind of its own), 1 a rounded rectangle or
// its outline from its signed distance, 2 a glyph, whose coverage is lifted
// for light text the way Skia's gamma preblend does, 3 a box shadow, the
// rounded rectangle's distance through a Gaussian of sigma mode.y.
MSL :: `
#include <metal_stdlib>
using namespace metal;

struct VIn {
	float2 pos [[attribute(0)]];
	float2 uv [[attribute(1)]];
	float4 color [[attribute(2)]];
	float2 local [[attribute(3)]];
	float4 shape [[attribute(4)]];
	float4 mode [[attribute(5)]];
};
struct VOut {
	float4 pos [[position]];
	float2 uv;
	float4 color;
	float2 local;
	float4 shape [[flat]];
	float4 mode [[flat]];
};

vertex VOut vs2d(VIn in [[stage_in]], constant float4 &screen [[buffer(0)]]) {
	VOut o;
	float2 p = in.pos / screen.xy * 2.0 - 1.0;
	o.pos = float4(p.x, -p.y, 0.0, 1.0);
	o.uv = in.uv;
	o.color = in.color;
	o.local = in.local;
	o.shape = in.shape;
	o.mode = in.mode;
	return o;
}

static float rrect_dist(float2 p, float4 shape) {
	float2 q = abs(p) - shape.xy + shape.z;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - shape.z;
}

static float erf_approx(float x) {
	float s = sign(x);
	float a = abs(x);
	float t = 1.0 + (0.278393 + (0.230389 + 0.078108 * (a * a)) * a) * a;
	t *= t;
	return s - s / (t * t);
}

struct Clip {
	float4 rect; // in points; a negative width for none
	float4 turn; // centre, sine, cosine
	float4 screen; // density
};

fragment float4 fs2d(VOut in [[stage_in]], texture2d<float> tex [[texture(0)]], sampler s [[sampler(0)]], constant Clip &clip [[buffer(0)]]) {
	if (clip.rect.z >= 0.0) {
		float2 d = in.pos.xy / clip.screen.x - clip.turn.xy;
		float2 p = clip.turn.xy + float2(d.x * clip.turn.w + d.y * clip.turn.z, -d.x * clip.turn.z + d.y * clip.turn.w);
		if (p.x < clip.rect.x || p.y < clip.rect.y || p.x >= clip.rect.x + clip.rect.z || p.y >= clip.rect.y + clip.rect.w) discard_fragment();
	}
	int kind = int(in.mode.x + 0.5);
	if (kind == 1) {
		float d = rrect_dist(in.local, in.shape);
		if (in.shape.w > 0.0) d = abs(d + in.shape.w * 0.5) - in.shape.w * 0.5;
		float a = clamp(0.5 - d / max(fwidth(d), 1e-4), 0.0, 1.0);
		return float4(in.color.rgb, in.color.a * a);
	}
	if (kind == 2) {
		float cov = tex.sample(s, in.uv).a;
		float lum = dot(in.color.rgb, float3(0.2126, 0.7152, 0.0722));
		return float4(in.color.rgb, in.color.a * pow(cov, 1.0 - 0.45 * lum));
	}
	if (kind == 3) {
		float d = rrect_dist(in.local, in.shape);
		float sigma = max(in.mode.y, 0.01);
		float a = 0.5 - 0.5 * erf_approx(d / (sigma * 1.41421356));
		return float4(in.color.rgb, in.color.a * a);
	}
	return float4(in.color.rgb, in.color.a * tex.sample(s, in.uv).a);
}
`
