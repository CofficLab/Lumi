import Foundation
import Testing
@testable import PluginLLMProviderMLX

/// 决定从 Hugging Face 仓库里拉哪些文件。
///
/// 白名单与排除规则一旦回归，用户会遇到两类问题：多下了用不到的其他框架权重
/// （几十 GB 白等），或者漏下 MLX 加载必需的配置与分词器（下载完成却加载失败）。
@Suite("MLX 下载文件筛选")
struct MLXDownloadFileFilterTests {

    @Test("保留 MLX 加载需要的文件", arguments: [
        "config.json",
        "tokenizer.json",
        "tokenizer_config.json",
        "model.safetensors",
        "model-00001-of-00004.safetensors",
        "merges.txt",
        "vocab.txt",
        "tokenizer.model",
        "vocab.tiktoken",
        "chat_template.jinja",
        "configuration.py",
    ])
    func keepsRequiredFiles(path: String) {
        #expect(MLXDownloadManager.isRequiredFile(path))
    }

    @Test("排除其它框架的权重", arguments: [
        "onnx/model.onnx",
        "flax_model.msgpack",
        "tf_model.h5",
        "pytorch_model.bin",
    ])
    func dropsOtherFrameworkWeights(path: String) {
        #expect(!MLXDownloadManager.isRequiredFile(path))
    }

    @Test("排除文档与许可证", arguments: ["README.md", "readme.md", "LICENSE", "docs/LICENSE"])
    func dropsDocumentation(path: String) {
        #expect(!MLXDownloadManager.isRequiredFile(path))
    }

    @Test("排除 git 元数据")
    func dropsGitMetadata() {
        #expect(!MLXDownloadManager.isRequiredFile(".git/config"))
        #expect(!MLXDownloadManager.isRequiredFile("nested/.git/HEAD"))
    }

    @Test("排除未列入白名单的后缀", arguments: [
        "model.bin",
        "weights.pt",
        "notes.md",
        "archive.zip",
        "image.png",
    ])
    func dropsUnknownExtensions(path: String) {
        #expect(!MLXDownloadManager.isRequiredFile(path))
    }

    @Test("后缀匹配不区分大小写")
    func matchingIsCaseInsensitive() {
        #expect(MLXDownloadManager.isRequiredFile("MODEL.SAFETENSORS"))
        #expect(!MLXDownloadManager.isRequiredFile("README.MD"))
    }

    @Test("排除规则作用于整条路径而非仅文件名")
    func exclusionLooksAtWholePath() {
        #expect(!MLXDownloadManager.isRequiredFile("onnx/config.json"))
        #expect(MLXDownloadManager.isRequiredFile("shards/config.json"))
    }

    @Test("同名的许可证与配置按文件名区分")
    func filenameTakesPrecedenceOverPath() {
        #expect(!MLXDownloadManager.isRequiredFile("LICENSE"))
        #expect(MLXDownloadManager.isRequiredFile("license/config.json"))
    }
}
