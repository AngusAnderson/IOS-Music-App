import UIKit

@MainActor enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let notifier = UINotificationFeedbackGenerator()
    
    static func prepare() {
        light.prepare(); medium.prepare(); rigid.prepare(); notifier.prepare()
    }
    
    static func play() { medium.impactOccurred() }
    static func transport() { light.impactOccurred() }
    static func queued() { notifier.notificationOccurred(.success) }
    
    static func toggle(isOn: Bool) {
        if isOn { rigid.impactOccurred(intensity: 0.9) }
        else { light.impactOccurred(intensity: 0.6) }
    }
    
    static func error() { notifier.notificationOccurred(.error) }
}
