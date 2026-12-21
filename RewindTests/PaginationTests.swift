import Foundation
import Testing
@testable import Rewind

@Suite("Section pagination")
struct PaginationTests {
    @Test("First page of a long list shows ten items and offers Next only")
    func firstPage() {
        let window = PageWindow(total: 87, pageSize: 10, requestedPage: 0)
        #expect(window.range == 0..<10)
        #expect(window.pageCount == 9)
        #expect(!window.hasPrevious)
        #expect(window.hasNext)
        #expect(window.label == "1–10 of 87")
    }

    @Test("Last page holds the remainder and offers Prev only")
    func lastPage() {
        let window = PageWindow(total: 87, pageSize: 10, requestedPage: 8)
        #expect(window.range == 80..<87)
        #expect(window.hasPrevious)
        #expect(!window.hasNext)
        #expect(window.label == "81–87 of 87")
    }

    @Test("Out-of-range pages clamp, e.g. after a refresh returns a shorter list")
    func clamping() {
        #expect(PageWindow(total: 25, pageSize: 10, requestedPage: 99).page == 2)
        #expect(PageWindow(total: 25, pageSize: 10, requestedPage: -4).page == 0)
        #expect(PageWindow(total: 20, pageSize: 10, requestedPage: 2).range == 10..<20)
    }

    @Test("Short and empty lists are a single page")
    func singlePage() {
        let short = PageWindow(total: 10, pageSize: 10, requestedPage: 0)
        #expect(short.pageCount == 1)
        #expect(short.range == 0..<10)

        let empty = PageWindow(total: 0, pageSize: 10, requestedPage: 3)
        #expect(empty.pageCount == 1)
        #expect(empty.range.isEmpty)
        #expect(empty.page == 0)
    }
}
