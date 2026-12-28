import Metal
// The shaders are compiled when the app opens, so check them at build time.
do { _ = try MTLCreateSystemDefaultDevice()!.makeLibrary(source: shaderSource, options: nil) } catch { print("shader error:", error); exit(1) }
