//  The one alert for an opened planned-workout file: replace the next N
//  workouts, or add the file to the end. Cancel changes nothing.

import SwiftUI
import SwiftData

struct PendingProgramImport: Identifiable {
    let id = UUID()
    let document: ProgramDocument
    let prompt: ProgramImportPrompt
}

extension View {
    /// Shows the import alert while `pending` is set. `onFinished` gets the result of
    /// the button that was tapped. Cancel does not call it.
    func programImportAlert(
        pending: Binding<PendingProgramImport?>,
        onFinished: @escaping (Result<ProgramImportResult, Error>, ProgramImportMode) -> Void
    ) -> some View {
        modifier(ProgramImportAlertModifier(pending: pending, onFinished: onFinished))
    }
}

private struct ProgramImportAlertModifier: ViewModifier {
    @Environment(\.modelContext) private var modelContext
    @Binding var pending: PendingProgramImport?
    let onFinished: (Result<ProgramImportResult, Error>, ProgramImportMode) -> Void

    func body(content: Content) -> some View {
        content.alert(
            pending?.prompt.title ?? "",
            isPresented: Binding(
                get: { pending != nil },
                set: { if !$0 { pending = nil } }
            ),
            presenting: pending
        ) { item in
            Button(item.prompt.replaceTitle) {
                run(item, mode: .replaceNext)
            }
            .accessibilityIdentifier(AccessibilityID.importReplaceNext)
            Button(item.prompt.addTitle) {
                run(item, mode: .addToEnd)
            }
            .accessibilityIdentifier(AccessibilityID.importAddToEnd)
            Button(item.prompt.cancelTitle, role: .cancel) {}
                .accessibilityIdentifier(AccessibilityID.importCancel)
        } message: { item in
            Text(item.prompt.message)
        }
    }

    private func run(_ item: PendingProgramImport, mode: ProgramImportMode) {
        let result = Result {
            try ProgramImportService.importDocument(item.document, context: modelContext, mode: mode)
        }
        onFinished(result, mode)
    }
}
