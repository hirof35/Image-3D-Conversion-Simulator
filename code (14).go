package main

import (
	"flag"
	"fmt"
	"image"
	_ "image/gif"
	_ "image/jpeg"
	_ "image/png"
	"log"
	"os"
)

func main() {
	inPath := flag.String("in", "", "入力画像パス (PNG/JPEG/GIF)")
	outPath := flag.String("out", "output.obj", "出力OBJパス")
	scale := flag.Float64("scale", 3.0, "高さスケール")
	step := flag.Int("step", 2, "サンプリング間隔（大きいほど軽量）")
	invert := flag.Bool("invert", false, "明暗を反転")
	flag.Parse()

	if *inPath == "" {
		log.Fatal("使い方: go run main.go -in input.png -out output.obj [-scale 3.0] [-step 2] [-invert]")
	}
	if *step < 1 {
		*step = 1
	}

	f, err := os.Open(*inPath)
	if err != nil {
		log.Fatal(err)
	}
	defer f.Close()

	img, _, err := image.Decode(f)
	if err != nil {
		log.Fatal(err)
	}

	bounds := img.Bounds()
	imgW := bounds.Dx()
	imgH := bounds.Dy()

	cols := (imgW + *step - 1) / *step
	rows := (imgH + *step - 1) / *step
	if cols < 2 || rows < 2 {
		log.Fatal("画像サイズが小さすぎます")
	}

	outFile, err := os.Create(*outPath)
	if err != nil {
		log.Fatal(err)
	}
	defer outFile.Close()

	span := 10.0
	cellX := span / float64(cols-1)
	cellZ := span / float64(rows-1)

	fmt.Fprintf(outFile, "# Image to 3D OBJ (Go)\n")

	for r := 0; r < rows; r++ {
		py := bounds.Min.Y + r*(*step)
		if py >= bounds.Max.Y {
			py = bounds.Max.Y - 1
		}
		for c := 0; c < cols; c++ {
			px := bounds.Min.X + c*(*step)
			if px >= bounds.Max.X {
				px = bounds.Max.X - 1
			}
			rgba := image.RGBAAt(img, px, py) // 下のヘルパーまたは At 経由で取得
			_ = rgba
			cr, cg, cb, _ := img.At(px, py).RGBA()
			rf := float64(cr) / 65535.0
			gf := float64(cg) / 65535.0
			bf := float64(cb) / 65535.0

			lum := 0.299*rf + 0.587*gf + 0.114*bf
			if *invert {
				lum = 1.0 - lum
			}
			x := float64(c)*cellX - span/2.0
			y := lum * (*scale)
			z := float64(r)*cellZ - span/2.0

			fmt.Fprintf(outFile, "v %.4f %.4f %.4f %.3f %.3f %.3f\n", x, y, z, rf, gf, bf)
		}
	}

	for r := 0; r < rows-1; r++ {
		for c := 0; c < cols-1; c++ {
			a := r*cols + c + 1
			b := r*cols + c + 2
			d := (r+1)*cols + c + 1
			e := (r+1)*cols + c + 2
			fmt.Fprintf(outFile, "f %d %d %d\nf %d %d %d\n", a, d, b, b, d, e)
		}
	}

	fmt.Printf("完了: %s (%dx%d -> %dx%d vertices)\n", *outPath, imgW, imgH, cols, rows)
}
