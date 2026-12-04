//
//  BannerIcon.swift
//  OpenCARWINGS
//
//  Created by Tenaya Masai on 30.11.2026.
//

import Foundation
import UIKit

extension UIImageView {
    /// App icon shown at the side of in-app notification banners.
    static func bannerIcon() -> UIImageView {
        let view = UIImageView(image: UIImage(named: "BannerIcon"))
        view.contentMode = .scaleAspectFill
        view.layer.cornerRadius = 7
        view.layer.cornerCurve = .continuous
        view.clipsToBounds = true
        return view
    }
}
