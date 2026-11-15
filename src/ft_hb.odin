package systemv2

import "core:c"

// The FreeType and HarfBuzz entry points the text uses, the same subset
// Designobo's renderer binds (renderer/src/freetype.odin, harfbuzz.odin),
// linked here from Homebrew rather than built for wasm. Structs are declared
// only up to the fields read.

foreign import freetype "system:freetype"
foreign import harfbuzz "system:harfbuzz"

FT_Error :: c.int
FT_Library :: distinct rawptr

FT_Vector :: struct {
	x, y: c.long,
}

FT_Outline :: struct {
	n_contours: u16,
	n_points:   u16,
	points:     [^]FT_Vector,
	tags:       [^]u8,
	contours:   [^]u16,
	flags:      c.int,
}

FT_Bitmap :: struct {
	rows:         c.uint,
	width:        c.uint,
	pitch:        c.int,
	buffer:       [^]u8,
	num_grays:    u16,
	pixel_mode:   u8,
	palette_mode: u8,
	palette:      rawptr,
}

FT_Glyph_Slot :: struct {
	library, face, next: rawptr,
	glyph_index:         c.uint,
	generic:             [2]rawptr,
	metrics:             [8]c.long,
	linear_hori_advance: c.long,
	linear_vert_advance: c.long,
	advance:             FT_Vector,
	format:              u32,
	bitmap:              FT_Bitmap,
	bitmap_left:         c.int,
	bitmap_top:          c.int,
	outline:             FT_Outline,
}

FT_Face_Rec :: struct {
	num_faces, face_index, face_flags, style_flags, num_glyphs: c.long,
	family_name, style_name:                                    cstring,
	num_fixed_sizes:                                            c.int,
	available_sizes:                                            rawptr,
	num_charmaps:                                               c.int,
	charmaps:                                                   rawptr,
	generic:                                                    [2]rawptr,
	bbox:                                                       [4]c.long,
	units_per_em:                                               u16,
	ascender, descender, height:                                i16,
	max_advance_width, max_advance_height:                      i16,
	underline_position, underline_thickness:                    i16,
	glyph:                                                      ^FT_Glyph_Slot,
}
FT_Face :: ^FT_Face_Rec

FT_Raster_Params :: struct {
	target:      ^FT_Bitmap,
	source:      rawptr,
	flags:       c.int,
	gray_spans:  rawptr,
	black_spans: rawptr,
	bit_test:    rawptr,
	bit_set_:    rawptr,
	user:        rawptr,
	clip_box:    [4]c.long,
}

FT_LOAD_NO_SCALE :: 1 << 0
FT_LOAD_NO_HINTING :: 1 << 1
FT_LOAD_NO_BITMAP :: 1 << 3
FT_LOAD_IGNORE_TRANSFORM :: 1 << 11
FT_PIXEL_MODE_GRAY :: 2
FT_RASTER_FLAG_AA :: 1

@(default_calling_convention = "c")
foreign freetype {
	FT_Init_FreeType :: proc(library: ^FT_Library) -> FT_Error ---
	FT_New_Memory_Face :: proc(library: FT_Library, base: [^]byte, size: c.long, index: c.long, face: ^FT_Face) -> FT_Error ---
	FT_Load_Glyph :: proc(face: FT_Face, glyph: c.uint, flags: i32) -> FT_Error ---
	FT_Outline_Render :: proc(library: FT_Library, outline: ^FT_Outline, params: ^FT_Raster_Params) -> FT_Error ---
}

Hb_Blob :: distinct rawptr
Hb_Face :: distinct rawptr
Hb_Font :: distinct rawptr
Hb_Buffer :: distinct rawptr

Hb_Glyph_Info :: struct {
	codepoint: u32, // glyph id after shaping
	mask:      u32,
	cluster:   u32, // byte offset of the cluster's first character
	var1:      u32,
	var2:      u32,
}

Hb_Glyph_Position :: struct {
	x_advance, y_advance: i32,
	x_offset, y_offset:   i32,
	var:                  u32,
}

Hb_Feature :: struct {
	tag, value, start, end: u32,
}

HB_MEMORY_MODE_READONLY :: 1
HB_DIRECTION_LTR :: 4

hb_tag :: #force_inline proc "contextless" (s: string) -> u32 {
	return u32(s[0]) << 24 | u32(s[1]) << 16 | u32(s[2]) << 8 | u32(s[3])
}

@(default_calling_convention = "c")
foreign harfbuzz {
	hb_blob_create :: proc(data: [^]byte, length: c.uint, mode: c.int, user_data: rawptr, destroy: rawptr) -> Hb_Blob ---
	hb_face_create :: proc(blob: Hb_Blob, index: c.uint) -> Hb_Face ---
	hb_font_create :: proc(face: Hb_Face) -> Hb_Font ---
	hb_font_get_nominal_glyph :: proc(font: Hb_Font, unicode: rune, glyph: ^u32) -> b32 ---
	hb_buffer_create :: proc() -> Hb_Buffer ---
	hb_buffer_clear_contents :: proc(buffer: Hb_Buffer) ---
	hb_buffer_add_utf8 :: proc(buffer: Hb_Buffer, text: [^]u8, text_length: c.int, item_offset: c.uint, item_length: c.int) ---
	hb_buffer_set_direction :: proc(buffer: Hb_Buffer, direction: c.int) ---
	hb_buffer_set_script :: proc(buffer: Hb_Buffer, script: u32) ---
	hb_buffer_get_glyph_infos :: proc(buffer: Hb_Buffer, length: ^c.uint) -> [^]Hb_Glyph_Info ---
	hb_buffer_get_glyph_positions :: proc(buffer: Hb_Buffer, length: ^c.uint) -> [^]Hb_Glyph_Position ---
	hb_script_from_iso15924_tag :: proc(tag: u32) -> u32 ---
	hb_shape :: proc(font: Hb_Font, buffer: Hb_Buffer, features: [^]Hb_Feature, num_features: c.uint) ---
}
