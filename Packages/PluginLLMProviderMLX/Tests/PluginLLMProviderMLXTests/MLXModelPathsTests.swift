import Foundation
import Testing
@testable import PluginLLMProviderMLX

/// 模型目录布局与路径净化。
///
/// 模型 ID 直接来自 Hugging Face 的 `owner/name`，其中出现的 `.`、`..` 或分隔符
/// 若不净化，会让下载落到模型根目录之外，甚至覆盖别的模型。
@MainActor
@Suite("MLX 模型目录布局", .serialized)
struct MLXModelPathsTests {

    private func withInjectedRoot(_ body: (URL) -> Void) {
        let root = MLXProviderTestDoubles.makeTemporaryDirectory("paths")
        MLXModelPaths.configure(rootDirectory: root)
        body(root)
    }

    @Test("模型目录按 owner/name 分层")
    func modelDirectoryMirrorsModelID() {
        withInjectedRoot { root in
            let directory = MLXModelPaths.modelDirectory(for: "mlx-community/Qwen3-0.6B-4bit")
            #expect(directory == root.appendingPathComponent("models/mlx-community/Qwen3-0.6B-4bit", isDirectory: true))
        }
    }

    @Test("模型根目录位于注入根目录之下")
    func modelsDirectoryIsUnderRoot() {
        withInjectedRoot { root in
            #expect(MLXModelPaths.modelsDirectory == root.appendingPathComponent("models", isDirectory: true))
        }
    }

    @Test("路径穿越片段被替换，不能逃出模型根目录")
    func traversalComponentsAreNeutralized() {
        withInjectedRoot { root in
            let directory = MLXModelPaths.modelDirectory(for: "../../etc/passwd")
            #expect(directory.path.hasPrefix(root.path))
            #expect(!directory.path.contains(".."))
        }
    }

    @Test("反斜杠被替换，避免在其它平台被当作分隔符")
    func backslashIsReplaced() {
        withInjectedRoot { root in
            let directory = MLXModelPaths.modelDirectory(for: "owner\\name")
            #expect(directory.path.hasPrefix(root.path))
            #expect(directory.lastPathComponent == "owner_name")
        }
    }

    @Test("空白与空片段回退为占位符", arguments: ["  ", ".", ".."])
    func blankComponentsFallBack(component: String) {
        withInjectedRoot { root in
            let directory = MLXModelPaths.modelDirectory(for: component)
            #expect(directory.path.hasPrefix(root.path))
            #expect(directory.lastPathComponent == "_")
        }
    }

    @Test("首尾空白被裁掉")
    func surroundingWhitespaceIsTrimmed() {
        withInjectedRoot { _ in
            let directory = MLXModelPaths.modelDirectory(for: " mlx-community /Qwen3-0.6B-4bit")
            #expect(directory.lastPathComponent == "Qwen3-0.6B-4bit")
        }
    }
}
