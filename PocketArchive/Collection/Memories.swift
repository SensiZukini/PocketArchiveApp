import PhotosUI
import SwiftUI

/// Where a copy came from, in your own words: a line, a day and a photo.
struct MemorySection: View {
    @Bindable var holding: Holding
    let changed: () -> Void
    @Environment(\.theme) private var theme
    @State private var item: PhotosPickerItem?
    @State private var unreadable = false

    var body: some View {
        Section("Memory") {
            TextField("Where did you get it? Who was there?", text: $holding.memory, axis: .vertical).accessibilityIdentifier("copy-memory")
            if holding.memoryDate == nil {
                Button("Add the day") { holding.memoryDate = holding.purchaseDate ?? Date() }
            } else {
                DatePicker("Day", selection: Binding(get: { holding.memoryDate ?? Date() }, set: { holding.memoryDate = $0 }), displayedComponents: .date)
                Button("Remove the day", role: .destructive) { holding.memoryDate = nil }
            }
            if let d = holding.memoryPhoto, let image = UIImage(data: d) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 220).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous)).accessibilityLabel("Your photo")
            }
            PhotosPicker(holding.memoryPhoto == nil ? "Add a photo" : "Choose another photo", selection: $item, matching: .images)
                .onChange(of: item) { take() }
                .alert("That photo couldn't be read", isPresented: $unreadable) { Button("OK", role: .cancel) {} } message: { Text("It may not be on this iPhone yet.") }
            if holding.memoryPhoto != nil { Button("Remove the photo", role: .destructive) { holding.memoryPhoto = nil; changed() } }
        }
        .listRowBackground(theme.surface)
    }

    private func take() {
        guard item != nil else { return }
        Task {
            // At three pixels to a point this is about as sharp as an iPhone's screen.
            if let photo = await ImageSanitizer.load(item, aspect: nil, maxSide: 480) { holding.memoryPhoto = photo; changed() } else { unreadable = true }
        }
    }
}

/// A memory on the card's page, like a note kept in the binder with it.
struct MemoryNote: View {
    let holding: Holding
    @Environment(\.theme) private var theme
    var body: some View {
        NavigationLink(value: Screen.holding(holding)) {
            VStack(alignment: .leading, spacing: 10) {
                if let d = holding.memoryPhoto, let image = UIImage(data: d) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 260).clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                }
                if !holding.memory.isEmpty { Text(holding.memory).font(.custom("Noteworthy-Light", size: 18, relativeTo: .body)).multilineTextAlignment(.leading) }
                if let day = holding.memoryDate { Text(day.formatted(date: .long, time: .omitted)).font(.footnote).foregroundStyle(.quiet) }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface).overlay(alignment: .top) { Rectangle().fill(theme.gold.opacity(0.7)).frame(height: 2) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable).accessibilityElement(children: .combine).accessibilityIdentifier("memory-note")
    }
}
