import KitLLM

@MainActor
final class OrnithMLXProvider: MLXProviderBase {
    init() {
        super.init(providerID: "mlx-ornith", displayName: "Ornith")
    }
}
