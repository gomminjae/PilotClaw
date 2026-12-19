import PreviewMacroText
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros
@_spi(PluginMessage) import SwiftCompilerPluginMessageHandling

struct PreviewCaption: ExpressionMacro {
    static func expansion(
        of node: some FreestandingMacroExpansionSyntax,
        in context: some MacroExpansionContext
    ) throws -> ExprSyntax {
        guard let argument = node.arguments.first?.expression else {
            throw MacroError.missingArgument
        }
        return "\(literal: macroPrefix) + String(\(argument))"
    }
}

private enum MacroError: Error {
    case missingArgument
    case unknownMacro
}

@main
struct PreviewMacroPlugin: PluginProvider {
    func resolveMacro(moduleName: String, typeName: String) throws -> Macro.Type {
        guard moduleName == "PreviewMacros", typeName == "PreviewCaption" else {
            throw MacroError.unknownMacro
        }
        return PreviewCaption.self
    }

    static func main() throws {
        let connection = try StandardIOMessageConnection()
        try CompilerPluginMessageListener(connection: connection, provider: Self()).main()
    }
}
