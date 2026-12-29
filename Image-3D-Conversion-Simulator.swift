import SwiftUI
import SceneKit
import UniformTypeIdentifiers

enum ConversionMode: String, CaseIterable, Identifiable {
    case heightmap = "ハイトマップ"
    case columns = "柱状アート"
    case layers = "3Dレイヤー"
    var id: String { rawValue }
}

struct ImageTo3DView: View {
    @State private var mode: ConversionMode = .heightmap
    @State private var heightScale: Double = 3.0
    @State private var resolution: Int = 64
    @State private var layerCount: Int = 6
    @State private var invertHeight: Bool = false
    @State private var showPicker = false
    @State private var statusMessage = "サンプル画像を読み込み中..."
    @State private var currentImage: CGImage? = Self.makeSampleCGImage()
    @State private var exportURL: URL?

    var body: some View {
        VStack(spacing: 0) {
            Scene3DContainer(
                cgImage: currentImage,
                mode: mode,
                heightScale: Float(heightScale),
                resolution: resolution,
                layerCount: layerCount,
                invertHeight: invertHeight
            )
            .ignoresSafeArea(edges: .top)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button("画像を選択") { showPicker = true }
                        .buttonStyle(.borderedProminent)
                    Button("サンプル") {
                        currentImage = Self.makeSampleCGImage()
                        statusMessage = "サンプル地形を表示中"
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button("OBJ出力") {
                        exportOBJ()
                    }
                    .buttonStyle(.bordered)
                }

                Picker("モード", selection: $mode) {
                    ForEach(ConversionMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("高さ: \(heightScale, specifier: "%.1f")")
                    Slider(value: $heightScale, in: 0.5...8.0)
                }

                HStack {
                    Text("解像度: \(resolution)")
                    Slider(value: Binding(
                        get: { Double(resolution) },
                        set: { resolution = Int($0) }
                    ), in: 24...128, step: 8)
                }

                if mode == .layers {
                    Stepper("レイヤー数: \(layerCount)", value: $layerCount, in: 2...16)
                }

                Toggle("明暗を反転", isOn: $invertHeight)

                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .background(.ultraThinMaterial)
        }
        .fileImporter(
            isPresented: $showPicker,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url),
               let cg = Self.cgImage(from: data) {
                currentImage = cg
                statusMessage = "読込完了: \(url.lastPathComponent)"
            } else {
                statusMessage = "画像の読み込みに失敗しました"
            }
        }
        .sheet(item: Binding(
            get: { exportURL.map(IdentifiableURL.init) },
            set: { exportURL = $0?.url }
        )) { item in
            ShareSheet(items: [item.url])
        }
    }

    private func exportOBJ() {
        guard let cg = currentImage else { return }
        let obj = Image3DMeshBuilder.buildOBJ(
            cgImage: cg,
            resolution: resolution,
            heightScale: Float(heightScale),
            invert: invertHeight
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("image-to-3d.obj")
        do {
            try obj.write(to: url, atomically: true, encoding: .utf8)
            exportURL = url
            statusMessage = "OBJを出力しました"
        } catch {
            statusMessage = "OBJ出力エラー: \(error.localizedDescription)"
        }
    }

    private static func cgImage(from data: Data) -> CGImage? {
        #if os(iOS)
        return UIImage(data: data)?.cgImage
        #elseif os(macOS)
        guard let img = NSImage(data: data) else { return nil }
        var rect = CGRect(origin: .zero, size: img.size)
        return img.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        #endif
    }

    private static func makeSampleCGImage() -> CGImage? {
        let w = 128, h = 128
        var rgba = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let nx = Double(x) / Double(w) - 0.5
                let ny = Double(y) / Double(h) - 0.5
                let d = sqrt(nx * nx + ny * ny)
                let v = max(0.0, min(1.0, (1.0 - d * 1.8) * 0.7 + 0.3 * sin(nx * 14) * cos(ny * 14)))
                let idx = (y * w + x) * 4
                rgba[idx] = UInt8(60 + v * 195)
                rgba[idx + 1] = UInt8(110 + v * 130)
                rgba[idx + 2] = UInt8(220 - v * 120)
                rgba[idx + 3] = 255
            }
        }
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        return ctx.makeImage()
    }
}

private struct IdentifiableURL: Identifiable {
    let id = UUID()
    let url: URL
}

struct Scene3DContainer: UIViewRepresentable {
    let cgImage: CGImage?
    let mode: ConversionMode
    let heightScale: Float
    let resolution: Int
    let layerCount: Int
    let invertHeight: Bool

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = SCNScene()
        view.backgroundColor = UIColor(red: 0.06, green: 0.07, blue: 0.10, alpha: 1.0)
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        guard let scene = view.scene, let cgImage else { return }
        scene.rootNode.childNodes.forEach { $0.removeFromParentNode() }

        let root = Image3DMeshBuilder.buildNode(
            cgImage: cgImage,
            mode: mode,
            heightScale: heightScale,
            resolution: resolution,
            layerCount: layerCount,
            invert: invertHeight
        )
        scene.rootNode.addChildNode(root)
    }
}

enum Image3DMeshBuilder {
    static func sampleRGBA(cgImage: CGImage, w: Int, h: Int) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return pixels }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        return pixels
    }

    static func buildNode(
        cgImage: CGImage,
        mode: ConversionMode,
        heightScale: Float,
        resolution: Int,
        layerCount: Int,
        invert: Bool
    ) -> SCNNode {
        let w = resolution, h = resolution
        let pixels = sampleRGBA(cgImage: cgImage, w: w, h: h)
        let root = SCNNode()
        let span: Float = 10.0
        let cell = span / Float(max(1, w - 1))

        switch mode {
        case .heightmap:
            let geo = buildHeightGeometry(pixels: pixels, w: w, h: h, span: span, heightScale: heightScale, invert: invert)
            root.addChildNode(SCNNode(geometry: geo))

        case .columns:
            let step = max(1, w / 36)
            let boxGeo = SCNBox(width: CGFloat(cell * Float(step) * 0.88), height: 1, length: CGFloat(cell * Float(step) * 0.88), chamferRadius: 0.02)
            for y in stride(from: 0, to: h, by: step) {
                for x in stride(from: 0, to: w, by: step) {
                    let i = (y * w + x) * 4
                    let r = Float(pixels[i]) / 255
                    let g = Float(pixels[i + 1]) / 255
                    let b = Float(pixels[i + 2]) / 255
                    let lum = 0.299 * r + 0.587 * g + 0.114 * b
                    let height = max(0.08, (invert ? 1 - lum : lum) * heightScale)

                    let mat = SCNMaterial()
                    mat.diffuse.contents = UIColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1)
                    let node = SCNNode(geometry: boxGeo.copy() as? SCNGeometry)
                    node.geometry?.materials = [mat]
                    node.scale = SCNVector3(1, height, 1)
                    node.position = SCNVector3(
                        Float(x) * cell - span / 2,
                        height / 2,
                        Float(y) * cell - span / 2
                    )
                    root.addChildNode(node)
                }
            }

        case .layers:
            let plane = SCNPlane(width: CGFloat(span), height: CGFloat(span))
            plane.firstMaterial?.isDoubleSided = true
            plane.firstMaterial?.diffuse.contents = cgImage
            for l in 0..<layerCount {
                let t = Float(l) / Float(max(1, layerCount - 1))
                let node = SCNNode(geometry: plane)
                node.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
                node.position = SCNVector3(0, t * heightScale, 0)
                node.opacity = CGFloat(0.25 + 0.75 * t)
                root.addChildNode(node)
            }
        }
        return root
    }

    private static func buildHeightGeometry(
        pixels: [UInt8], w: Int, h: Int, span: Float, heightScale: Float, invert: Bool
    ) -> SCNGeometry {
        var verts: [SCNVector3] = []
        var colors: [SIMD4<Float>] = []
        var indices: [Int32] = []
        let cell = span / Float(max(1, w - 1))

        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                let r = Float(pixels[i]) / 255
                let g = Float(pixels[i + 1]) / 255
                let b = Float(pixels[i + 2]) / 255
                let lum = 0.299 * r + 0.587 * g + 0.114 * b
                let yVal = (invert ? 1 - lum : lum) * heightScale
                verts.append(SCNVector3(Float(x) * cell - span / 2, yVal, Float(y) * cell - span / 2))
                colors.append(SIMD4<Float>(r, g, b, 1))
            }
        }

        for y in 0..<(h - 1) {
            for x in 0..<(w - 1) {
                let a = Int32(y * w + x)
                let b = Int32(y * w + x + 1)
                let c = Int32((y + 1) * w + x)
                let d = Int32((y + 1) * w + x + 1)
                indices.append(contentsOf: [a, c, b, b, c, d])
            }
        }

        let vSrc = SCNGeometrySource(vertices: verts)
        let cData = Data(bytes: colors, count: colors.count * MemoryLayout<SIMD4<Float>>.size)
        let cSrc = SCNGeometrySource(
            data: cData, semantic: .color, vectorCount: colors.count,
            usesFloatComponents: true, componentsPerVector: 4,
            bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0, dataStride: MemoryLayout<SIMD4<Float>>.size
        )
        let idxData = Data(bytes: indices, count: indices.count * MemoryLayout<Int32>.size)
        let elem = SCNGeometryElement(data: idxData, primitiveType: .triangles, primitiveCount: indices.count / 3, bytesPerIndex: MemoryLayout<Int32>.size)
        return SCNGeometry(sources: [vSrc, cSrc], elements: [elem])
    }

    static func buildOBJ(cgImage: CGImage, resolution: Int, heightScale: Float, invert: Bool) -> String {
        let w = resolution, h = resolution
        let pixels = sampleRGBA(cgImage: cgImage, w: w, h: h)
        let span: Float = 10.0
        let cell = span / Float(max(1, w - 1))

        var out = "# Image to 3D OBJ (Swift)\n"
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                let r = Float(pixels[i]) / 255
                let g = Float(pixels[i + 1]) / 255
                let b = Float(pixels[i + 2]) / 255
                let lum = 0.299 * r + 0.587 * g + 0.114 * b
                let yVal = (invert ? 1 - lum : lum) * heightScale
                out += String(format: "v %.4f %.4f %.4f %.3f %.3f %.3f\n", Float(x) * cell - span / 2, yVal, Float(y) * cell - span / 2, r, g, b)
            }
        }
        for y in 0..<(h - 1) {
            for x in 0..<(w - 1) {
                let a = y * w + x + 1
                let b = y * w + x + 2
                let c = (y + 1) * w + x + 1
                let d = (y + 1) * w + x + 2
                out += "f \(a) \(c) \(b)\nf \(b) \(c) \(d)\n"
            }
        }
        return out
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
