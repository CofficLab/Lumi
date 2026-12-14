import KitLLM

@MainActor
final class NemotronMLXProvider: MLXProviderBase {
    init() {
        super.init(providerID: "mlx-nemotron", displayName: "Nemotron")
    }
}
