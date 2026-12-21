import UIKit
import CarPlay

@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        let status = CPListItem(text: "Zenser Live Sport", detailText: "CarPlay verbunden")
        let info = CPListItem(text: "Video", detailText: "Videowiedergabe wird in einer weiteren Version eingerichtet.")
        let root = CPListTemplate(title: "Zenser Live Sport", sections: [CPListSection(items: [status, info])])
        interfaceController.setRootTemplate(root, animated: false, completion: nil)
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnect interfaceController: CPInterfaceController) {
        self.interfaceController = nil
    }
}
