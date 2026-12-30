import UIKit

// 同一条内容在推荐、分类、收藏中共用一份会话状态，与控制器的复用无关。
final class FeedVideo {
    let id: String
    let author: String
    let caption: String
    let channel: String
    let likes: Int
    let saves: Int
    let url: URL
    let cover: UIImage
    var liked = false
    var saved = false
    var followed = false
    var comments: [String]

    init(_ id: String, _ author: String, _ channel: String, _ caption: String,
         _ likes: Int, _ saves: Int, _ comments: [String], url: URL, cover: UIImage) {
        self.id = id
        self.author = author
        self.channel = channel
        self.caption = caption
        self.likes = likes
        self.saves = saves
        self.comments = comments
        self.url = url
        self.cover = cover
    }

    static func samples() -> [FeedVideo] {
        let data: [(String, String, String, String, Int, Int, [String])] = [
            ("9701049", "向海而行", "旅行", "沿着海岸线一直走，等一场日落。 \n#海边日记  #公路旅行", 126307, 7284, ["想在这里坐一下午", "山的背面就是海。", "下次旅行就去海边"]),
            ("5534171", "橘子还没睡", "萌宠", "才认识五分钟，就拿我的手当磨牙棒了。 #小奶猫", 85310, 3490, ["好小一只！", "这双眼睛太犯规了"]),
            ("3942468", "雨夜散步", "旅行", "下雨的街道会多出一层霓虹。 \n#城市漫步  #东京街头", 41572, 3880, ["喜欢雨伞上的光", "像一帧电影"]),
            ("20270648", "阿林的咖啡角", "美食", "练了一个月，终于倒出一颗完整的心。 #咖啡拉花", 27931, 1325, ["我的总是变成一团奶泡", "今天也想喝一杯"]),
            ("12130312", "山野来信", "旅行", "走进森林，拐弯就遇到一场大雨。 #瀑布  #徒步", 53418, 890, ["隔着屏幕都觉得凉快"]),
            ("12104621", "一颗黑芝麻", "萌宠", "今天的捕猎目标是我的手指。 #猫咪日常", 8832, 472, ["小爪子好可爱", "躲在这里等你呢"]),
            ("4797151", "潮汐观察员", "旅行", "从天上看，海浪给沙滩缝了一圈白边。 #航拍", 35125, 1063, ["看着好解压"]),
            ("20628289", "奶猫托儿所", "萌宠", "点名时间，看看谁又挤在了一起。 #毛孩子", 23911, 764, ["一家人就是要整整齐齐"])
        ]
        let loaded = data.map { name, author, category, caption, likes, saves, comments in
            FeedVideo(name, author, category, caption, likes, saves, comments,
                      url: Bundle.main.url(forResource: name, withExtension: "mp4")!,
                      cover: UIImage(named: name + ".jpg")!)
        }
        return loaded
    }
}

extension UIColor {
    static let accentRed = UIColor(red: 1, green: 0.16, blue: 0.32, alpha: 1)
}

extension UIButton {
    func symbol(_ name: String, size: CGFloat, weight: UIImage.SymbolWeight = .regular) {
        setImage(UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: weight)), for: .normal)
    }
}
