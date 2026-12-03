import SwiftUI
import UIKit

struct RowSwipeAction: Identifiable {
    let id = UUID()
    let title: String
    let systemImage: String
    let tint: Color
    let handler: () -> Void
}

// MARK: - Horizontal-only pan

private struct HorizontalPan: UIGestureRecognizerRepresentable {
    let canBegin: (_ velocityX: CGFloat) -> Bool
    let onChanged: (_ translationX: CGFloat) -> Void
    let onEnded: (_ translationX: CGFloat, _ velocityX: CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(canBegin: canBegin)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.canBegin = canBegin
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view).x

        switch recognizer.state {
        case .changed:
            onChanged(translation)
        case .ended, .cancelled, .failed:
            onEnded(translation, recognizer.velocity(in: recognizer.view).x)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var canBegin: (CGFloat) -> Bool

        init(canBegin: @escaping (CGFloat) -> Bool) {
            self.canBegin = canBegin
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else {
                return false
            }

            let velocity = pan.velocity(in: pan.view)

            guard abs(velocity.x) > abs(velocity.y) * 1.5 else {
                return false
            }

            return canBegin(velocity.x)
        }
    }
}

// MARK: - Modifier

private struct RowSwipeActionsModifier: ViewModifier {
    let actions: [RowSwipeAction]

    @State private var offset: CGFloat = 0
    @State private var isOpen = false

    private let buttonWidth: CGFloat = 84

    private var revealWidth: CGFloat {
        buttonWidth * CGFloat(actions.count)
    }

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .overlay(alignment: .leading) {
                actionButtons
                    .frame(width: revealWidth)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.vertical, 4)
                    .offset(x: -revealWidth + offset)
            }
            .clipped()
            .gesture(
                HorizontalPan(
                    canBegin: { velocityX in
                        isOpen ? velocityX < 0 : velocityX > 0
                    },
                    onChanged: { translation in
                        let base = isOpen ? revealWidth : 0
                        offset = min(revealWidth, max(0, base + translation))
                    },
                    onEnded: { _, velocityX in
                        let projected = offset + velocityX * 0.15

                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                            isOpen = projected > revealWidth / 2
                            offset = isOpen ? revealWidth : 0
                        }
                    }
                )
            )
    }

    private var actionButtons: some View {
        HStack(spacing: 0) {
            ForEach(actions) { action in
                Button {
                    close()
                    action.handler()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: action.systemImage)
                            .font(.title3)

                        Text(action.title)
                            .font(.caption2.weight(.semibold))
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(.white)
                    .frame(width: buttonWidth)
                    .frame(maxHeight: .infinity)
                    .background(action.tint)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func close() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            isOpen = false
            offset = 0
        }
    }
}

extension View {
    func rowSwipeActions(_ actions: [RowSwipeAction]) -> some View {
        modifier(RowSwipeActionsModifier(actions: actions))
    }
}
