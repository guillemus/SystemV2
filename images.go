package main

import (
	"bytes"
	"image"
	"io"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"strings"

	"github.com/egoist/mygo/ui"
	_ "golang.org/x/image/bmp"
	_ "golang.org/x/image/tiff"
	_ "golang.org/x/image/webp"
)

// Pictures are decoded off the main thread, no larger than where they show.

type imageKey struct {
	path string
	side int
}

type picture struct {
	bitmap *ui.Bitmap
	w, h   int // of the file
}

var (
	pictures    = map[imageKey]*picture{} // nil while loading, or when it can't be read
	picturesRev = ui.NewSignal(0)
)

// loadPictures decodes right away, for tests.
var loadPicturesNow bool

func pictureOf(path string, side int) *picture {
	picturesRev.Get()
	key := imageKey{path, side}
	p, asked := pictures[key]
	if asked {
		return p
	}
	pictures[key] = nil
	if loadPicturesNow {
		pictures[key] = decodePicture(path, side)
		return pictures[key]
	}
	send := post
	if send == nil {
		return nil
	}
	go func() {
		p := decodePicture(path, side)
		send(func() {
			pictures[key] = p
			picturesRev.Set(picturesRev.Peek() + 1)
		})
	}()
	return nil
}

// bitmap is the picture at path as an Image takes it, nil until read.
func bitmap(path string, side int) ui.ImageSource {
	if path == "" {
		return nil
	}
	if p := pictureOf(path, side); p != nil {
		return p.bitmap
	}
	return nil
}

func decodePicture(path string, side int) *picture {
	if strings.EqualFold(filepath.Ext(path), ".heic") {
		// Go has no HEIC decoder; macOS does.
		png := thumbPath(path)
		if !exists(png) {
			os.MkdirAll(filepath.Dir(png), 0o755)
			if err := exec.Command("sips", "-s", "format", "png", path, "--out", png).Run(); err != nil {
				log.Println("converting", path, err)
				return nil
			}
		}
		path = png
	}
	f, err := os.Open(path)
	if err != nil {
		return nil
	}
	defer f.Close()
	data, err := io.ReadAll(f)
	if err != nil {
		return nil
	}
	config, format, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil {
		return nil
	}
	p := &picture{w: config.Width, h: config.Height}
	switch format {
	case "png", "jpeg", "gif":
		p.bitmap, err = ui.DecodeBitmapScaled(data, side)
		if err != nil {
			return nil
		}
		// A photo shows upright, which may turn it on its side.
		if w, h := ui.ImageSize(p.bitmap); (w > h) != (p.w > p.h) && w != h {
			p.w, p.h = p.h, p.w
		}
	default:
		img, _, err := image.Decode(bytes.NewReader(data))
		if err != nil {
			return nil
		}
		p.bitmap = ui.NewBitmap(img)
	}
	return p
}

// measure stores an image's size the first time it's shown.
func measure(i int64) {
	f := file(i)
	if f.W != 0 || post == nil {
		return
	}
	if p := pictureOf(f.Path, 176); p != nil {
		w, h := p.w, p.h
		post(func() {
			if file(i).W == 0 {
				setFilePixels(i, w, h)
			}
		})
	}
}
