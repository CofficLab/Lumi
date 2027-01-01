import EditorKernel
import EditorTextView
import Foundation

public enum EditorNavigationCommands {
    public static let goBack = "builtin.go-back"
    public static let goForward = "builtin.go-forward"
    public static let goToDefinition = "builtin.go-to-definition"
    public static let goToDeclaration = "builtin.go-to-declaration"
    public static let goToTypeDefinition = "builtin.go-to-type-definition"
    public static let goToImplementation = "builtin.go-to-implementation"

    public struct Descriptor: Sendable {
        public let id: String
        public let title: String
        public let icon: String
        public let order: Int
        public let binding: EditorCommandBinding?

        public init(
            id: String,
            title: String,
            icon: String,
            order: Int,
            binding: EditorCommandBinding?
        ) {
            self.id = id
            self.title = title
            self.icon = icon
            self.order = order
            self.binding = binding
        }
    }

    public static let descriptors: [Descriptor] = [
        Descriptor(
            id: goBack,
            title: String(localized: "Go Back", bundle: .module),
            icon: "arrow.left",
            order: 470,
            binding: EditorCommandBindings.goBack
        ),
        Descriptor(
            id: goForward,
            title: String(localized: "Go Forward", bundle: .module),
            icon: "arrow.right",
            order: 480,
            binding: EditorCommandBindings.goForward
        ),
        Descriptor(
            id: goToDefinition,
            title: String(localized: "Go to Definition", bundle: .module),
            icon: "arrow.right.square",
            order: 490,
            binding: EditorCommandBindings.goToDefinition
        ),
        Descriptor(
            id: goToDeclaration,
            title: String(localized: "Go to Declaration", bundle: .module),
            icon: "doc.badge.plus",
            order: 492,
            binding: nil
        ),
        Descriptor(
            id: goToTypeDefinition,
            title: String(localized: "Go to Type Definition", bundle: .module),
            icon: "square.on.square",
            order: 494,
            binding: nil
        ),
        Descriptor(
            id: goToImplementation,
            title: String(localized: "Go to Implementation", bundle: .module),
            icon: "arrowtriangle.right.square",
            order: 496,
            binding: EditorCommandBindings.goToImplementation
        ),
    ]
}

@MainActor
public final class EditorNavigationContextMenuContributor: SuperEditorContextMenuContributor {
    public let id = "builtin.navigation.context-menu"

    public init() {}

    public func provideContextMenuItems(
        context: EditorCommandContext,
        state: EditorState,
        textView: TextView?
    ) -> [EditorContextMenuItemSuggestion] {
        EditorNavigationCommands.descriptors.map { descriptor in
            state.navigationContextMenuItem(for: descriptor, textView: textView)
        }
    }
}
