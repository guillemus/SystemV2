package systemv2

import "app:db"
import "core:fmt"
import "core:hash"
import "core:log"
import "core:os"
import "core:path/filepath"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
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

// attach links the file at path to card c. A card's first image becomes its cover.
attach :: proc(c: Card_Id, raw: string) -> (id: int) {
	path := strings.trim_right(raw, "/")
	fi, err := os.stat(path, context.temp_allocator)
	if err != nil do return
	f := File {
		card  = c,
		path  = path,
		name  = filepath.base(path),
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
	first_image := f.kind == .Image && card(c).cover == 0
	if first_image do for i in files_of(c) do if file(i).kind == .Image do first_image = false
	made, err2 := db.file_create(f)
	id = made
	check(err2)
	changed()
	if first_image && id != 0 do set_card_cover(c, id)
	if f.kind == .Video && id != 0 do probe_video(id)
	return
}

// paste_keys attaches what's on the clipboard to the open card on ⌘V: files copied in Finder,
// else an image. Text is left to the field being typed in.
paste_keys :: proc() {
	if app.card == 0 || app.search || app.viewer != 0 do return
	for &e in ui.events {
		if e.kind != .Key || e.handled || e.key != .V || e.mods != {.Cmd} do continue
		paths := dui.clipboard_files(ui)
		if len(paths) == 0 && .Paste in dui.edit_commands(ui) do return
		e.handled = true
		for p in paths do attach(app.card, p)
		if len(paths) == 0 do paste_image(app.card)
		// A step of its own, not part of what was being typed.
		history_commit(typing = false)
		return
	}
}

// A pasted image has no file to link, so it's saved in the app's folder. It stays there when
// taken off its card, for undo.
@(private = "file")
paste_image :: proc(c: Card_Id) {
	bytes, mime := dui.clipboard_image(ui)
	if len(bytes) == 0 do return
	dir := fmt.tprintf("%s/pasted/%d", db.app_dir(), time.to_unix_nanoseconds(time.now()))
	path := fmt.tprintf("%s/image.%s", dir, strings.trim_prefix(mime, "image/"))
	os.make_directory_all(dir)
	if err := os.write_entire_file(path, bytes); err != nil {
		log.warnf("saving the pasted image: %v", err)
		return
	}
	attach(c, path)
}

// file_meta is the line under a file's name: "Image · 1440×900 · 2h ago".
file_meta :: proc(i: int) -> string {
	f := file(i)
	switch f.kind {
	case .Image:
		if f.w == 0 {
			info := dui.image_info(ui, f.path)
			if info.state == .Ready {
				f.w, f.h = i32(info.size.x), i32(info.size.y)
				set_file_pixels(i, f.w, f.h)
			}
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
	for i in files_of(c) do if file(i).kind == .Image || file(i).kind == .Video do append(&out, i)
	return out[:]
}

// open_file opens a file: images and videos full size, the rest in the
// app macOS picks.
open_file :: proc(i: int) {
	f := file(i)
	if f.kind == .Image || f.kind == .Video {
		app.viewer = i
		return
	}
	run({"open", f.path})
}

// download puts a copy of a file in ~/Downloads, under a name not yet taken.
download :: proc(i: int) {
	f := file(i)
	name := f.name
	extension := filepath.ext(f.path)
	if filepath.ext(name) == "" {
		name = fmt.tprintf("%s%s", name, extension)
	}

	folder := fmt.tprintf("%s/Downloads", os.get_env("HOME", context.temp_allocator))
	stem := strings.trim_suffix(name, filepath.ext(name))
	target := fmt.tprintf("%s/%s", folder, name)
	for n := 2; os.exists(target); n += 1 {
		target = fmt.tprintf("%s/%s %d%s", folder, stem, n, filepath.ext(name))
	}

	if err := os.copy_file(target, f.path); err != nil {
		log.warnf("copying %s to Downloads: %v", f.path, err)
		dui.toast(ui, "Couldn't save to Downloads", {duration = 3})
		return
	}
	dui.toast(ui, "Saved to Downloads", {duration = 2})
}

reveal :: proc(i: int) {
	run({"open", "-R", file(i).path})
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
	f := file(i)
	h := hash.fnv32a(transmute([]u8)f.path)
	return fmt.tprintf("%s/thumbs/%x/%s.png", db.app_dir(), h, filepath.base(f.path))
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
	f := file(i)
	h := hash.fnv32a(transmute([]u8)f.path)
	dir := fmt.aprintf("%s/thumbs/%x", db.app_dir(), h)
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
		set_file_count(p.file, p.path, p.seconds)
		delete(p.path)
	}
}
