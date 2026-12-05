import SwiftUI

struct CupertinoMixes: View {
    let state: AppState

    var body: some View {
        if let id = state.playlistInbox.editionID,
           state.session == nil || state.session?.librarian != nil {
            CupertinoInboxEdition(state: state, id: id)
        } else {
            GeometryReader { geometry in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Mixes").font(CU.title(34)).accessibilityAddTraits(.isHeader)
                        let wide = geometry.size.width >= 760
                        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                                          : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
                        layout {
                            VStack(alignment: .leading, spacing: 16) {
                                CUPanel { CupertinoSavedMixesShelf(state: state) }
                                CUPanel { CupertinoInboxShelf(state: state) }
                            }
                            CUPanel { CupertinoMixShelf(state: state) }
                                .frame(width: wide ? min(400, geometry.size.width * 0.36) : nil)
                        }
                    }
                    .padding(.horizontal, CU.Space.xl)
                    .padding(.top, 8)
                    .pageBottomClearance()
                }
            }
        }
    }


}

/// Abstract jacket art for editions, whose shelf metadata has no cover URL.
struct MixSleeve: View {
    let variant: Int
    var showRecord = false

    var body: some View {
        Canvas { context, size in
            let side = min(size.height, size.width / (showRecord ? 1.32 : 1))
            let x = (size.width - side * (showRecord ? 1.32 : 1)) / 2
            let y = (size.height - side) / 2
            let jacket = CGRect(x: x, y: y, width: side, height: side)
            if showRecord {
                let disc = jacket.offsetBy(dx: side * 0.32, dy: 0)
                context.fill(Path(ellipseIn: disc), with: .color(.black))
                for ring in 1...14 {
                    let inset = CGFloat(ring) * side / 45
                    context.stroke(Path(ellipseIn: disc.insetBy(dx: inset, dy: inset)),
                                   with: .color(.white.opacity(0.14)), lineWidth: 0.7)
                }
                context.fill(Path(ellipseIn: disc.insetBy(dx: side * 0.32, dy: side * 0.32)), with: .color(CU.accent))
            }
            context.clip(to: Path(roundedRect: jacket, cornerRadius: 4))
            context.fill(Path(jacket), with: .color(Color(red: 0.96, green: 0.85, blue: 0.72)))
            let bands: [Color] = variant.isMultiple(of: 2)
                ? [.pink, .red, .purple, .indigo] : [.orange, .teal, .blue, .indigo]
            for (index, color) in bands.enumerated() {
                let band = CGRect(x: x + side * 0.12, y: y + CGFloat(index) * side * 0.22,
                                  width: side * 1.55, height: side * 1.75)
                context.fill(Path(ellipseIn: band), with: .color(color.opacity(0.74)))
            }
        }
        .accessibilityHidden(true)
    }
}
