package systemv2

import "core:fmt"
import "core:hash"
import "core:os"
import "core:path/filepath"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "libs:dui"

// Files on a card are linked where they lie. Images and videos show; the
// rest open in their own app. macOS draws the thumbnails of videos and
// tells their length.

IMAGE_EXT :: []string{"png", "jpg", "jpeg", "gif", "webp", "bmp", "tif", "tiff", "heic"}
VIDEO_EXT :: []string{"mov", "mp4", "m4v", "webm", "mkv", "avi"}

@(private = "file")
ext_in :: proc(path: string, exts: []string) -> bool {
	e := strings.to_lower(strings.trim_prefix(filepath.ext(path), "."), context.temp_allocator)
	for x in exts do if x == e do return true
	return false
}

// attach links the file at path to card c.
attach :: proc(c: Card_Id, raw: string) {
	path := strings.trim_right(raw, "/")
	fi, err := os.stat(path, context.temp_allocator)
	if err != nil do return
	f := File {
		card  = c,
		path  = strings.clone(path),
		name  = strings.clone(filepath.base(path)),
		added = now(),
	}
	switch {
	case fi.type == .Directory:
		f.kind = .Folder
		if kids, kerr := os.read_all_directory_by_path(path, context.temp_allocator); kerr == nil {
			for k in kids do if !strings.has_prefix(k.name, ".") do f.count += 1
		}
	case ext_in(path, IMAGE_EXT):
		f.kind = .Image
		f.size = fi.size
	case ext_in(path, VIDEO_EXT):
		f.kind = .Video
		f.size = fi.size
	case:
		f.size = fi.size
	}
	append(&db.files, f)
	if f.kind == .Video do probe_video(len(db.files) - 1)
	touch()
}

// file_meta is the line under a file's name: "Image · 1440×900 · 2h ago".
file_meta :: proc(i: int) -> string {
	f := &db.files[i]
	switch f.kind {
	case .Image:
		if f.w == 0 {
			info := dui.image_info(ui, f.path)
			if info.state == .Ready do f.w, f.h = i32(info.size.x), i32(info.size.y)
		}
		if f.w > 0 do return fmt.tprintf("Image · %d×%d · %s", f.w, f.h, ago(f.added))
		return fmt.tprintf("Image · %s", ago(f.added))
	case .Video:
		if f.count > 0 do return fmt.tprintf("Video · %d:%02d · %s", f.count / 60, f.count % 60, ago(f.added))
		return fmt.tprintf("Video · %s", ago(f.added))
	case .Folder:
		return fmt.tprintf("Folder · %d item%s · %s", f.count, f.count == 1 ? "" : "s", home_path(f.path))
	case .File:
		return fmt.tprintf("File · %s · %s", size_text(f.size), home_path(f.path))
	}
	return ""
}

file_kind_name :: proc(k: File_Kind) -> string {
	switch k {
	case .Image:
		return "Image"
	case .Video:
		return "Video"
	case .Folder:
		return "Folder"
	case .File:
		return "File"
	}
	return ""
}

file_icon :: proc(k: File_Kind) -> Icon {
	switch k {
	case .Image:
		return .Image
	case .Video:
		return .Video
	case .Folder:
		return .Folder
	case .File:
		return .File
	}
	return .File
}

size_text :: proc(n: i64) -> string {
	switch {
	case n < 1024:
		return fmt.tprintf("%d B", n)
	case n < 1024 * 1024:
		return fmt.tprintf("%d KB", (n + 512) / 1024)
	case n < 1024 * 1024 * 1024:
		return fmt.tprintf("%.1f MB", f64(n) / (1024 * 1024))
	}
	return fmt.tprintf("%.1f GB", f64(n) / (1024 * 1024 * 1024))
}

// home_path writes the home folder as ~.
home_path :: proc(p: string) -> string {
	home := os.get_env("HOME", context.temp_allocator)
	if home != "" && strings.has_prefix(p, home) do return fmt.tprintf("~%s", p[len(home):])
	return p
}

// Media are the images and videos of a card, which the viewer steps through.
media_of :: proc(c: Card_Id) -> []int {
	out := make([dynamic]int, context.temp_allocator)
	for i in files_of(c) do if db.files[i].kind == .Image || db.files[i].kind == .Video do append(&out, i)
	return out[:]
}

// open_file opens a file: images and videos full size, the rest in the
// app macOS picks.
open_file :: proc(i: int) {
	f := db.files[i]
	if f.kind == .Image || f.kind == .Video {
		app.viewer = i
		return
	}
	run({"open", f.path})
}

reveal :: proc(i: int) {
	run({"open", "-R", db.files[i].path})
}

// run starts a command and lets it be.
run :: proc(args: []string) {
	cmd := make([]string, len(args))
	for a, i in args do cmd[i] = strings.clone(a)
	thread.create_and_start_with_poly_data(cmd, proc(cmd: []string) {
			state, out, errs, err := os.process_exec({command = cmd}, context.allocator)
			_ = state
			if err == nil {
				delete(out)
				delete(errs)
			}
			for a in cmd do delete(a)
			delete(cmd)
		}, self_cleanup = true)
}

// Video thumbnails, drawn by Quick Look into the app's folder.

thumb_path :: proc(i: int) -> string {
	f := db.files[i]
	h := hash.fnv32a(transmute([]u8)f.path)
	return fmt.tprintf("%s/thumbs/%x/%s.png", app_dir(), h, filepath.base(f.path))
}

@(private = "file")
thumb_seen: map[string]f64

// video_thumb is the thumbnail of a video, or "" while there's none yet.
video_thumb :: proc(i: int) -> string {
	p := thumb_path(i)
	if t, ok := thumb_seen[p]; ok && t < 0 do return p
	if t, ok := thumb_seen[p]; ok && ui.time - t < 1 do return ""
	key := strings.clone(p)
	if os.exists(p) {
		thumb_seen[key] = -1
		return p
	}
	if _, ok := thumb_seen[key]; !ok do probe_video(i)
	thumb_seen[key] = ui.time
	dui.wake(ui, ui.time + 1.05)
	return ""
}

@(private = "file")
Probe :: struct {
	path, dir: string,
	file:      int,
}

@(private = "file")
probe_video :: proc(i: int) {
	f := db.files[i]
	h := hash.fnv32a(transmute([]u8)f.path)
	dir := fmt.aprintf("%s/thumbs/%x", app_dir(), h)
	os.make_directory_all(dir)
	thread.create_and_start_with_poly_data(Probe{strings.clone(f.path), dir, i}, proc(p: Probe) {
			_, out, errs, err := os.process_exec({command = {"mdls", "-raw", "-name", "kMDItemDurationSeconds", p.path}}, context.allocator)
			if err == nil {
				if secs, ok := strconv.parse_f64(strings.trim_space(string(out))); ok do probe_done(p.file, p.path, i32(secs + 0.5))
				delete(out)
				delete(errs)
			}
			_, out, errs, err = os.process_exec({command = {"qlmanage", "-t", "-s", "640", "-o", p.dir, p.path}}, context.allocator)
			if err == nil {
				delete(out)
				delete(errs)
			}
			if ui != nil do dui.wake_from_thread(ui)
			delete(p.path)
			delete(p.dir)
		}, self_cleanup = true)
}

@(private = "file")
Probed :: struct {
	file:    int,
	path:    string,
	seconds: i32,
}

@(private = "file")
probed: [dynamic]Probed

@(private = "file")
probed_lock: sync.Mutex

@(private = "file")
probe_done :: proc(file: int, path: string, seconds: i32) {
	// The main thread takes it in probe_take.
	sync.guard(&probed_lock)
	append(&probed, Probed{file, strings.clone(path), seconds})
}

// probe_take puts video lengths found since the last frame on their files.
probe_take :: proc() {
	sync.guard(&probed_lock)
	for len(probed) > 0 {
		p := pop(&probed)
		if p.file < len(db.files) && db.files[p.file].path == p.path do db.files[p.file].count = p.seconds
		delete(p.path)
		db.dirty = true
	}
}
