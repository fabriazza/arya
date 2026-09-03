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

    // Draw glyph ourselves instead of relying on UIButton image rendering.
    // This keeps plus visible on first layout across all supported iOS versions.
    private let plusLayer: CAShapeLayer = {
        let layer = CAShapeLayer()
        layer.strokeColor = UIColor.black.cgColor
        layer.fillColor = UIColor.clear.cgColor
        layer.lineWidth = 4
        layer.lineCap = .round
        return layer
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureLayers()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureLayers()
    }

    private func configureLayers() {
        layer.addSublayer(gradientLayer)
        layer.addSublayer(plusLayer)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradientLayer.frame = bounds
        gradientLayer.cornerRadius = bounds.width / 2

        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let halfLength: CGFloat = 9
        let path = UIBezierPath()
        path.move(to: CGPoint(x: center.x - halfLength, y: center.y))
        path.addLine(to: CGPoint(x: center.x + halfLength, y: center.y))
        path.move(to: CGPoint(x: center.x, y: center.y - halfLength))
        path.addLine(to: CGPoint(x: center.x, y: center.y + halfLength))
        plusLayer.frame = bounds
        plusLayer.path = path.cgPath
    }
}
