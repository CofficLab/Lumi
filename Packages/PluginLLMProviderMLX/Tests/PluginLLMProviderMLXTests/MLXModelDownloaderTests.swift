import Foundation
import Testing
@testable import PluginLLMProviderMLX

/// 「模型是否已完整下载」是本地模型的唯一真相源。
///
/// 它同时被生成前的就绪检查与下载缓存扫描依赖：判定过严会让用户反复重下，
/// 判定过松会让模型在缺权重的情况下被送进加载流程，报出与真实原因无关的错误。
@Suite("MLX 模型完成标记")
struct MLXModelDownloaderTests {

    private func makeDirectory() -> URL {
        let url = MLXProviderTestDoubles.makeTemporaryDirectory("downloader")
        return url
    }

    private func write(_ content: String, to url: URL) throws {
        try Data(content.utf8).write(to: url)
    }

    /// 造一个结构完整、只差完成标记的模型目录。
    private func makeCompleteLayout(in directory: URL) throws {
        try write("{}", to: directory.appendingPathComponent("config.json"))
        try write("{}", to: directory.appendingPathComponent("tokenizer.json"))
        try write("weights", to: directory.appendingPathComponent("model.safetensors"))
    }

    @Test("标记与必需文件齐全时判定为已下载")
    func completeLayoutIsComplete() throws {
        let directory = makeDirectory()
        try makeCompleteLayout(in: directory)
        try MLXModelDownloader.markComplete(directory: directory)
        #expect(MLXModelDownloader.isComplete(directory: directory))
    }

    @Test("缺完成标记时不算已下载")
    func missingMarkerIsIncomplete() throws {
        let directory = makeDirectory()
        try makeCompleteLayout(in: directory)
        #expect(!MLXModelDownloader.isComplete(directory: directory))
    }

    @Test("缺 config.json 时不算已下载")
    func missingConfigIsIncomplete() throws {
        let directory = makeDirectory()
        try makeCompleteLayout(in: directory)
        try FileManager.default.removeItem(at: directory.appendingPathComponent("config.json"))
        try MLXModelDownloader.markComplete(directory: directory)
        #expect(!MLXModelDownloader.isComplete(directory: directory))
    }

    @Test("缺 tokenizer.json 时不算已下载")
    func missingTokenizerIsIncomplete() throws {
        let directory = makeDirectory()
        try makeCompleteLayout(in: directory)
        try FileManager.default.removeItem(at: directory.appendingPathComponent("tokenizer.json"))
        try MLXModelDownloader.markComplete(directory: directory)
        #expect(!MLXModelDownloader.isComplete(directory: directory))
    }

    @Test("空的 config.json 不算已下载")
    func emptyConfigIsIncomplete() throws {
        let directory = makeDirectory()
        try makeCompleteLayout(in: directory)
        try write("", to: directory.appendingPathComponent("config.json"))
        try MLXModelDownloader.markComplete(directory: directory)
        #expect(!MLXModelDownloader.isComplete(directory: directory))
    }

    @Test("没有权重文件时不算已下载")
    func missingWeightsIsIncomplete() throws {
        let directory = makeDirectory()
        try write("{}", to: directory.appendingPathComponent("config.json"))
        try write("{}", to: directory.appendingPathComponent("tokenizer.json"))
        try MLXModelDownloader.markComplete(directory: directory)
        #expect(!MLXModelDownloader.isComplete(directory: directory))
    }

    @Test("零字节权重不算已下载")
    func zeroByteWeightsIsIncomplete() throws {
        let directory = makeDirectory()
        try makeCompleteLayout(in: directory)
        try write("", to: directory.appendingPathComponent("model.safetensors"))
        try MLXModelDownloader.markComplete(directory: directory)
        #expect(!MLXModelDownloader.isComplete(directory: directory))
    }

    @Test("权重位于子目录时同样识别")
    func nestedWeightsAreFound() throws {
        let directory = makeDirectory()
        try write("{}", to: directory.appendingPathComponent("config.json"))
        try write("{}", to: directory.appendingPathComponent("tokenizer.json"))
        let nested = directory.appendingPathComponent("shards", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try write("weights", to: nested.appendingPathComponent("model-00001.safetensors"))
        try MLXModelDownloader.markComplete(directory: directory)
        #expect(MLXModelDownloader.isComplete(directory: directory))
    }

    @Test("目录不存在时不算已下载")
    func missingDirectoryIsIncomplete() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PluginLLMProviderMLXTests-absent-\(UUID().uuidString)")
        #expect(!MLXModelDownloader.isComplete(directory: directory))
    }
}
