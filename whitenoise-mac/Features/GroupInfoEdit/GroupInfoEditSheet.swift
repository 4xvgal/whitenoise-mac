//
//  GroupInfoEditSheet.swift
//  whitenoise-mac
//
//  Editing a group's picture, name and description in one sheet, opened from group info's Edit
//  button, its avatar, or its "Add Description" link. Ported from the iOS client's
//  `GroupInfoEditSheet`.
//

import SwiftUI
import UniformTypeIdentifiers

/// The group's picture, name and description, and the Save that publishes them to everyone in it.
///
/// Nothing reaches the group until Save: a picked picture goes through `AvatarCropSheet` and
/// waits here as a draft, like the New group panel's. The sheet sits over the inspector and leaves
/// it open whatever the save does, so the group's info reads back where it was edited.
struct GroupInfoEditSheet<CurrentAvatar: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: GroupInfoEditViewModel
    /// Seeds the initials avatar drawn once the picture is removed.
    let avatarSeed: String
    /// The group's published picture, drawn while the edit leaves it alone.
    let currentAvatar: CurrentAvatar

    @State private var isFileImporterPresented = false
    @State private var cropModel: AvatarCropViewModel?

    init(model: GroupInfoEditViewModel, avatarSeed: String, @ViewBuilder currentAvatar: () -> CurrentAvatar) {
        self.model = model
        self.avatarSeed = avatarSeed
        self.currentAvatar = currentAvatar()
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(L10n.string("Edit Group Info"))
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 16)

            GroupInfoEditAvatarPicker(
                name: model.name,
                avatarSeed: avatarSeed,
                imageEdit: model.imageEdit,
                showsImage: model.showsImage,
                isEnabled: !model.isSaving,
                currentAvatar: currentAvatar,
                onChoose: { isFileImporterPresented = true },
                onRemove: { model.removeImage() }
            )
            .padding(.top, 12)

            Form {
                SettingsSection(
                    footer: L10n.string(
                        "Everyone in the group will see this name and description. Leave the description blank to remove it."
                    )
                ) {
                    TextField(L10n.string("Group name"), text: $model.name)
                    TextField(L10n.string("Description"), text: $model.description, axis: .vertical)
                        .lineLimit(3...6)
                    SettingsErrorView(error: model.error)
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .disabled(model.isSaving)

            GroupInfoEditFooter(
                isSaving: model.isSaving,
                canSave: model.canSave,
                onCancel: { dismiss() },
                onSave: {
                    Task {
                        if await model.save() { dismiss() }
                    }
                }
            )
        }
        .frame(width: 440)
        .interactiveDismissDisabled(model.isSaving)
        .fileImporter(
            isPresented: $isFileImporterPresented,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                cropModel = AvatarCropViewModel(
                    loadData: { try await AvatarImageCropSource.data(fromFileURL: url) },
                    commit: { [model] data in
                        model.chooseImage(try await GroupDraftImage.prepared(fromCroppedImageData: data))
                    }
                )
            case .failure(let error):
                model.reportPickError(UserFacingError.message(for: error))
            }
        }
        .avatarCropSheet($cropModel)
        .groupChangeAdvisoryAlert(model.advisory)
        .onDisappear { model.cancel() }
    }
}

/// Sizes the sheet shares with whoever draws the group's current picture into it.
enum GroupInfoEditLayout {
    /// The New group panel's avatar size, so the two pictures read as one control.
    static let avatarSize: CGFloat = GroupDraftImagePicker.avatarSize
}

/// The picture at the top of the sheet, with the New group panel's pills underneath: Add photo
/// when there is none, otherwise Change photo with Remove photo beside it.
private struct GroupInfoEditAvatarPicker<CurrentAvatar: View>: View {
    let name: String
    let avatarSeed: String
    let imageEdit: GroupInfoEditViewModel.ImageEdit
    let showsImage: Bool
    let isEnabled: Bool
    let currentAvatar: CurrentAvatar
    let onChoose: () -> Void
    let onRemove: () -> Void

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 10) {
            Group {
                switch imageEdit {
                case .replaced(let draft):
                    ProfileImageAvatarView(
                        seed: avatarSeed,
                        initials: trimmedName,
                        sanitizedPictureURL: nil,
                        localImagePayload: draft.preview,
                        size: GroupInfoEditLayout.avatarSize,
                        isSelected: false
                    )
                case .unchanged where showsImage:
                    currentAvatar
                case .unchanged, .removed:
                    AvatarView(
                        seed: avatarSeed, initials: trimmedName, size: GroupInfoEditLayout.avatarSize, isSelected: false
                    )
                }
            }
            .frame(width: GroupInfoEditLayout.avatarSize, height: GroupInfoEditLayout.avatarSize)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.string("Group image"))

            HStack(spacing: 8) {
                Button(L10n.string(showsImage ? "Change photo" : "Add photo"), action: onChoose)
                    .accessibilityIdentifier("groupInfoEdit.image.choose")

                if showsImage {
                    Button(L10n.string("Remove photo"), action: onRemove)
                        .accessibilityIdentifier("groupInfoEdit.image.remove")
                }
            }
            .wnSecondaryButtonStyle()
            .controlSize(.small)
        }
        .disabled(!isEnabled)
        .frame(maxWidth: .infinity)
    }
}

private struct GroupInfoEditFooter: View {
    let isSaving: Bool
    let canSave: Bool
    let onCancel: () -> Void
    let onSave: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Spacer()
            if isSaving {
                ProgressView()
                    .controlSize(.small)
            }
            Button(L10n.string("Cancel"), role: .cancel, action: onCancel)
                .wnSecondaryButtonStyle()
                .keyboardShortcut(.cancelAction)
                .disabled(isSaving)
            Button(L10n.string("Save"), action: onSave)
                .wnPrimaryButtonStyle()
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }
}

// The previews run on the fake core, which only DEBUG builds contain.
#if DEBUG
    #Preview("Named, with a picture") {
        GroupInfoEditSheet(
            model: GroupInfoEditViewModel(
                accountRef: "preview",
                groupIdHex: "design-crew",
                published: .init(
                    name: "Design Crew", description: "Where the mockups go to be argued about.",
                    hasEncryptedImage: true, hasLegacyURLAvatar: false),
                runtime: FakeMarmotRuntime(accounts: [], storageRootPath: NSTemporaryDirectory())
            ),
            avatarSeed: "design-crew"
        ) {
            AvatarView(seed: "teal", initials: "DC", size: GroupInfoEditLayout.avatarSize, isSelected: false)
        }
    }

    #Preview("Unnamed, no picture") {
        GroupInfoEditSheet(
            model: GroupInfoEditViewModel(
                accountRef: "preview",
                groupIdHex: "unnamed",
                published: .init(name: "", description: "", hasEncryptedImage: false, hasLegacyURLAvatar: false),
                runtime: FakeMarmotRuntime(accounts: [], storageRootPath: NSTemporaryDirectory())
            ),
            avatarSeed: "unnamed"
        ) {
            EmptyView()
        }
    }
#endif
