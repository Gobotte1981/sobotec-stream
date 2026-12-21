import UIKit
import CarPlay

@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private var sessionConfiguration: CPSessionConfiguration?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        let configuration = CPSessionConfiguration(delegate: nil)
        sessionConfiguration = configuration
        let status: String
        #if compiler(>=6.4)
        if #available(iOS 27.3, *) {
            status = configuration.supportsVideoPlayback ? "Fahrzeug unterstützt Video" : "Nur Audio verfügbar"
        } else {
            status = "Video benötigt ein neueres iOS"
        }
        #else
        status = "Video-SDK noch nicht verfügbar"
        #endif
        let categories = ["Live-TV", "Filme", "Serien", "Favoriten"]
        let items = categories.map { category -> CPListItem in
            let item = CPListItem(text: category, detailText: "Medienbibliothek")
            item.handler = { [weak self] _, completion in
                let placeholder = CPListItem(text: "Noch keine Medien verfügbar", detailText: "Bibliotheksanbindung ausstehend")
                let template = CPListTemplate(title: category, sections: [CPListSection(items: [placeholder])])
                self?.interfaceController?.pushTemplate(template, animated: true, completion: nil)
                completion()
            }
            return item
        }
        let root = CPListTemplate(title: "Zenser Live Sport", sections: [
            CPListSection(items: items),
            CPListSection(items: [CPListItem(text: "CarPlay verbunden", detailText: status)])
        ])
        interfaceController.setRootTemplate(root, animated: false, completion: nil)
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnect interfaceController: CPInterfaceController) {
        self.interfaceController = nil
        sessionConfiguration = nil
    }
}
