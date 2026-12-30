import UIKit

// 导航留在容器上。作者、说明和互动按钮放在 VideoPage，跟随内容滑动。
final class HomeChrome {
    let header = UIStackView()
    private let footer = UIStackView()
    private let underline = UIView()
    private var tabs: [String: UIButton] = [:]

    func install(in view: UIView, action: @escaping (String) -> Void) {
        for bar in [header, footer] {
            bar.distribution = .fillEqually
            view.addSubview(bar)
        }
        header.layer.shadowOpacity = 0.4
        header.layer.shadowOffset = .init(width: 0, height: 1)
        header.layer.shadowRadius = 2
        for title in ["菜单", "美食", "萌宠", "旅行", "关注", "推荐", "搜索", "首页", "朋友", "添加视频", "消息", "我"] {
            let button = UIButton(type: .system)
            let top = header.arrangedSubviews.count < 7
            button.tintColor = .white
            button.accessibilityLabel = title
            button.addAction(UIAction { _ in action(title) }, for: .touchUpInside)
            switch title {
            case "菜单": button.symbol("line.3.horizontal", size: 23, weight: .medium)
            case "搜索": button.symbol("magnifyingglass", size: 22, weight: .semibold)
            case "添加视频": button.symbol("plus.rectangle", size: 30, weight: .semibold)
            default:
                button.setTitle(title, for: .normal)
                button.setTitleColor(.white, for: .normal)
                button.titleLabel?.font = .systemFont(ofSize: top ? 16 : 17, weight: .semibold)
                if top { tabs[title] = button }
                if !top && title != "首页" { button.alpha = 0.68 }
            }
            (top ? header : footer).addArrangedSubview(button)
        }
        underline.backgroundColor = .white
        underline.layer.cornerRadius = 1
        underline.translatesAutoresizingMaskIntoConstraints = false
        underline.widthAnchor.constraint(equalToConstant: 23).isActive = true
        underline.heightAnchor.constraint(equalToConstant: 2.5).isActive = true
        select("推荐")
    }

    func select(_ title: String) {
        underline.removeFromSuperview()
        for (name, button) in tabs {
            let active = name == title
            button.alpha = active ? 1 : 0.78
            button.titleLabel?.font = .systemFont(ofSize: active ? 19 : 16, weight: active ? .bold : .medium)
            if active {
                button.addSubview(underline)
                underline.centerXAnchor.constraint(equalTo: button.centerXAnchor).isActive = true
                underline.bottomAnchor.constraint(equalTo: button.bottomAnchor, constant: -2).isActive = true
            }
        }
    }

    func layout(in view: UIView) -> CGSize {
        let inset = view.safeAreaInsets
        let width = view.bounds.width - inset.left - inset.right
        let height = view.bounds.height - inset.bottom - 49
        header.frame = CGRect(x: inset.left, y: inset.top, width: width, height: 44)
        footer.frame = CGRect(x: inset.left, y: height, width: width, height: 49)
        return CGSize(width: view.bounds.width, height: height)
    }
}
