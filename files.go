package main

import (
	"fmt"
	"hash/fnv"
	"io"
	"io/fs"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"

	"systemv2/db"
)

// Files on a card are linked where they lie. Images and videos show; the rest open in their
// own app. macOS draws the thumbnails of videos and tells their length.

var (
	imageExt = []string{".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp", ".tif", ".tiff", ".heic"}
	videoExt = []string{".mov", ".mp4", ".m4v", ".webm", ".mkv", ".avi"}
)

// post runs on the main thread, once the current event is done. Nil without a window.
var post func(func())

// attach links the file at path to card c. A card's first image becomes its cover.
func attach(c CardID, raw string) int64 {
	path := strings.TrimRight(raw, "/")
	info, err := os.Stat(path)
	if err != nil {
		return 0
	}
	f := File{Card: c, Path: path, Name: filepath.Base(path), Added: now()}
	ext := strings.ToLower(filepath.Ext(path))
	switch {
	case info.IsDir():
		f.Kind = db.Folder
		kids, _ := os.ReadDir(path)
		for _, k := range kids {
			if !strings.HasPrefix(k.Name(), ".") {
				f.Count++
			}
		}
	case slices.Contains(imageExt, ext):
		f.Kind, f.Size = db.Image, info.Size()
	case slices.Contains(videoExt, ext):
		f.Kind, f.Size = db.Video, info.Size()
	default:
		f.Size = info.Size()
	}
	firstImage := f.Kind == db.Image && card(c).Cover == 0
	if firstImage {
		for _, i := range filesOf(c) {
			if file(i).Kind == db.Image {
				firstImage = false
			}
		}
	}
	id := base.CreateFile(f)
	changed()
	if firstImage && id != 0 {
		setCardCover(c, id)
	}
	if f.Kind == db.Video && id != 0 {
		probeVideo(id)
	}
	return id
}

// pasteImage attaches an image with no file to link, saved in the app's folder. It stays there
// when taken off its card, for undo.
func pasteImage(c CardID, data []byte, ext string, unixNano int64) {
	if len(data) == 0 {
		return
	}
	dir := filepath.Join(db.AppDir(), "pasted", strconv.FormatInt(unixNano, 10))
	path := filepath.Join(dir, "image."+ext)
	err := os.MkdirAll(dir, 0o755)
	if err == nil {
		err = os.WriteFile(path, data, 0o644)
	}
	if err != nil {
		log.Println("saving the pasted image:", err)
		return
	}
	attach(c, path)
}

func fileKindName(k db.FileKind) string {
	switch k {
	case db.Image:
		return "Image"
	case db.Video:
		return "Video"
	case db.Folder:
		return "Folder"
	}
	return "File"
}

func sizeText(n int64) string {
	switch {
	case n < 1024:
		return fmt.Sprintf("%d B", n)
	case n < 1024*1024:
		return fmt.Sprintf("%d KB", (n+512)/1024)
	case n < 1024*1024*1024:
		return fmt.Sprintf("%.1f MB", float64(n)/(1024*1024))
	}
	return fmt.Sprintf("%.1f GB", float64(n)/(1024*1024*1024))
}

// homePath writes the home folder as ~.
func homePath(p string) string {
	if home, _ := os.UserHomeDir(); home != "" && strings.HasPrefix(p, home) {
		return "~" + p[len(home):]
	}
	return p
}

// fileMeta is the line under a file's name: "Image · 1440×900 · 2h ago".
func fileMeta(i int64) string {
	f := file(i)
	switch f.Kind {
	case db.Image:
		if f.W > 0 {
			return fmt.Sprintf("Image · %d×%d · %s", f.W, f.H, ago(f.Added))
		}
		return "Image · " + ago(f.Added)
	case db.Video:
		if f.Count > 0 {
			return fmt.Sprintf("Video · %d:%02d · %s", f.Count/60, f.Count%60, ago(f.Added))
		}
		return "Video · " + ago(f.Added)
	case db.Folder:
		s := "s"
		if f.Count == 1 {
			s = ""
		}
		return fmt.Sprintf("Folder · %d item%s · %s", f.Count, s, homePath(f.Path))
	}
	return fmt.Sprintf("File · %s · %s", sizeText(f.Size), homePath(f.Path))
}

// mediaOf are the images and videos of a card, which the viewer steps through.
func mediaOf(c CardID) []int64 {
	var out []int64
	for _, i := range filesOf(c) {
		if k := file(i).Kind; k == db.Image || k == db.Video {
			out = append(out, i)
		}
	}
	return out
}

// download puts a copy of a file in ~/Downloads, under a name not yet taken.
func download(i int64) error {
	f := file(i)
	name := f.Name
	if filepath.Ext(name) == "" {
		name += filepath.Ext(f.Path)
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return err
	}
	folder := filepath.Join(home, "Downloads")
	ext := filepath.Ext(name)
	stem := strings.TrimSuffix(name, ext)
	target := filepath.Join(folder, name)
	for n := 2; exists(target); n++ {
		target = filepath.Join(folder, fmt.Sprintf("%s %d%s", stem, n, ext))
	}
	return copyFile(target, f.Path)
}

func exists(path string) bool {
	_, err := os.Lstat(path)
	return err == nil
}

func copyFile(to, from string) error {
	info, err := os.Stat(from)
	if err != nil {
		return err
	}
	if info.IsDir() {
		return os.CopyFS(to, os.DirFS(from))
	}
	in, err := os.Open(from)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := os.OpenFile(to, os.O_WRONLY|os.O_CREATE|os.O_EXCL, info.Mode()&fs.ModePerm)
	if err != nil {
		return err
	}
	_, err = io.Copy(out, in)
	if closeErr := out.Close(); err == nil {
		err = closeErr
	}
	return err
}

// run starts a command and lets it be.
func run(args ...string) {
	go func() {
		if err := exec.Command(args[0], args[1:]...).Run(); err != nil {
			log.Println(strings.Join(args, " "), err)
		}
	}()
}

// thumbDir is where macOS draws what the app can't decode itself.
func thumbDir(path string) string {
	h := fnv.New32a()
	h.Write([]byte(path))
	return filepath.Join(db.AppDir(), "thumbs", fmt.Sprintf("%x", h.Sum32()))
}

func thumbPath(path string) string {
	return filepath.Join(thumbDir(path), filepath.Base(path)+".png")
}

var probed = map[string]bool{}

// videoThumb is the thumbnail of a video, or "" while there's none yet.
func videoThumb(i int64) string {
	f := file(i)
	p := thumbPath(f.Path)
	if exists(p) {
		return p
	}
	if !probed[f.Path] && post != nil {
		post(func() { probeVideo(i) })
	}
	return ""
}

// probeVideo has Quick Look draw a video's thumbnail and Spotlight tell its length.
func probeVideo(i int64) {
	f := file(i)
	if post == nil || probed[f.Path] {
		return
	}
	probed[f.Path] = true
	send, dir := post, thumbDir(f.Path)
	go func() {
		seconds := -1.0
		if out, err := exec.Command("mdls", "-raw", "-name", "kMDItemDurationSeconds", f.Path).Output(); err == nil {
			if v, err := strconv.ParseFloat(strings.TrimSpace(string(out)), 64); err == nil {
				seconds = v
			}
		}
		if err := os.MkdirAll(dir, 0o755); err == nil {
			exec.Command("qlmanage", "-t", "-s", "640", "-o", dir, f.Path).Run()
		}
		send(func() {
			if seconds >= 0 {
				setFileCount(i, f.Path, int(seconds+0.5))
			} else {
				changed()
			}
		})
	}()
}
