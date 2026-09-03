import UIKit

/// A UIButton with a diagonal gradient background instead of a flat color -
/// UIButton.Configuration's baseBackgroundColor only supports a single flat
/// color. Used for the tab bar's round "+" button (see
/// AryaTabBarController) so it matches the web app's primary CTA gradient
/// (blue-400 -> emerald-400 -> cyan-300, see
/// app/assets/tailwind/application.css), pulled from
/// ../arya-landing's SignupForm.tsx.
final class GradientButton: UIButton {
    private let gradientLayer: CAGradientLayer = {
        let layer = CAGradientLayer()
        layer.colors = [
            UIColor(red: 0x60/255.0, green: 0xA5/255.0, blue: 0xFA/255.0, alpha: 1).cgColor,
            UIColor(red: 0x34/255.0, green: 0xD3/255.0, blue: 0x99/255.0, alpha: 1).cgColor,
            UIColor(red: 0x67/255.0, green: 0xE8/255.0, blue: 0xF9/255.0, alpha: 1).cgColor,
        ]
        layer.locations = [0, 0.5, 1]
        layer.startPoint = CGPoint(x: 0, y: 1)
        layer.endPoint = CGPoint(x: 1, y: 0)
        return layer
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.insertSublayer(gradientLayer, at: 0)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        layer.insertSublayer(gradientLayer, at: 0)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradientLayer.frame = bounds
        layer.cornerRadius = bounds.width / 2
        layer.masksToBounds = true
    }
}
