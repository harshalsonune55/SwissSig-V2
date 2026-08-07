import SwiftUI

/// The reader's face, wherever it appears: their own photo if they picked one, otherwise
/// their illustrated avatar.
///
/// One view for all of it so the circle is cropped the same way everywhere. The artwork is
/// drawn as an *overlay on a zero-influence `Color.clear` base* rather than as the view
/// itself — an aspect-fill image reports its own intrinsic size to the layout system, and
/// a photo that is not square then pushes the frame around and lands off-centre in its
/// circle. As an overlay it can only paint inside the square it is given, so the centre of
/// the picture is always the centre of the circle.
struct AvatarImageView: View {
    let avatar: Avatar
    /// The reader's own photo, when there is one.
    let customImage: UIImage?
    let size: CGFloat
    var borderWidth: CGFloat = 1.5
    var borderColor: Color = .white.opacity(0.22)

    var body: some View {
        Color.clear
            .overlay {
                if let customImage {
                    Image(uiImage: customImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(avatar.assetName)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(borderColor, lineWidth: borderWidth))
            .contentShape(Circle())
    }
}

#Preview {
    HStack(spacing: 20) {
        AvatarImageView(avatar: Avatar(index: 1), customImage: nil, size: 116)
        AvatarImageView(avatar: Avatar(index: 4), customImage: nil, size: 88)
        AvatarImageView(avatar: Avatar(index: 7), customImage: nil, size: 42)
    }
    .padding()
    .background(AppTheme.background)
    .preferredColorScheme(.dark)
}
