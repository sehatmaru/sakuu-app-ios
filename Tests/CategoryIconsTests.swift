import XCTest
@testable import Sakuu

final class CategoryIconsTests: XCTestCase {
    func testTheFirstIconsAreASubsetOfTheWholePool() {
        XCTAssertGreaterThanOrEqual(CategoryCatalog.featuredIcons.count, 14)
        XCTAssertTrue(Set(CategoryCatalog.featuredIcons).isSubset(of: Set(CategoryCatalog.allIcons)))
    }

    func testCollapsedShowsTheFirstSetAndExpandedShowsEverything() {
        XCTAssertEqual(CategoryCatalog.visibleIcons(expanded: false), CategoryCatalog.featuredIcons)
        XCTAssertEqual(CategoryCatalog.visibleIcons(expanded: true), CategoryCatalog.allIcons)
        XCTAssertGreaterThan(CategoryCatalog.allIcons.count, CategoryCatalog.featuredIcons.count)
    }

    func testAnIconOutsideTheFirstSetOpensTheWholeList() {
        XCTAssertFalse(CategoryCatalog.needsAllIcons(for: "fork.knife"))
        XCTAssertTrue(CategoryCatalog.needsAllIcons(for: "scissors"))
    }

    func testEveryColourIsAValidHex() {
        for hex in CategoryCatalog.colors {
            XCTAssertNotNil(UInt64(hex.dropFirst(), radix: 16), hex)
        }
    }

    private func category(_ color: String?) -> Sakuu.Category {
        Sakuu.Category(id: UUID().uuidString, name: "x", icon: "tag", color: color, type: .expense, systemKey: nil)
    }

    func testANewCategoryTakesTheColourTheOthersUseLeast() {
        let colors = CategoryCatalog.colors
        XCTAssertEqual(CategoryCatalog.leastUsedColor(among: []), colors[0])
        // however the stored hex is written
        XCTAssertEqual(CategoryCatalog.leastUsedColor(among: [category(colors[0].lowercased()), category(nil)]), colors[1])
        let everyOneButTheLast = colors.dropLast().map { category($0) }
        XCTAssertEqual(CategoryCatalog.leastUsedColor(among: everyOneButTheLast), colors.last)
    }
}
