//
//  AdvancedSettingsView.swift
//  md-preview
//
//  Tools most people set once or never: the classic renderer, the
//  command line tools and the app link approvals.
//

import SwiftUI

struct AdvancedSettingsView: View {
    @Bindable private var model = SettingsModel.shared

    var body: some View {
        Form {
            LabeledContent(columnLabel("Renderer")) {
                VStack(alignment: .leading, spacing: 6) {
                    // On for the web view: the native renderer is the
                    // renderer of the app, the web view the one before it.
                    Toggle(L("Use the classic renderer"), isOn: Binding(
                        get: { !model.usesNativeRenderer },
                        set: { model.usesNativeRenderer = !$0 }))
                    SettingsCaption(L("The classic renderer uses a web view. Turn it on if something does not work in the new renderer. It will be removed when the new renderer is complete."))
                }
            }
            .settingsGroupGap()

            LabeledContent(columnLabel("Command line tools")) {
                VStack(alignment: .leading, spacing: 6) {
                    Button(L("Install…")) {
                        appDelegate?.installCommandLineToolsFromSettings()
                    }
                    SettingsCaption(L("Adds mdp, md-preview, and markdown-preview to your PATH. Run it again after updating the app to refresh the commands."))
                }
            }
            .settingsGroupGap()

            LabeledContent(columnLabel("App links")) {
                VStack(alignment: .leading, spacing: 6) {
                    Button(L("Reset App Link Approvals")) {
                        ExternalLinkPolicy.reset(defaults: AppearanceMode.sharedDefaults())
                    }
                    SettingsCaption(L("Ask again before opening custom app links. Approvals are saved per URL scheme and shared with Quick Look."))
                }
            }
        }
        .formStyle(.columns)
    }
}
