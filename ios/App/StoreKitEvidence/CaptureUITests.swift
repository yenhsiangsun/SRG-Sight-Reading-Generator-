import StoreKitTest
import XCTest

final class CaptureUITests: XCTestCase {
    @MainActor
    private func element(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    @MainActor
    private func hit(_ app: XCUIApplication, _ item: XCUIElement) {
        let frame = item.frame
        let origin = app.frame.origin
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX - origin.x, dy: frame.midY - origin.y)).tap()
    }

    @MainActor
    private func photo(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func openPlans(_ app: XCUIApplication, english: Bool) {
        let plus = element(app, "Plus ↗")
        let title = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR label == %@", "Tonecraft Plus", "琢音 Plus")).firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 40), app.debugDescription)
        hit(app, plus)
        XCTAssertTrue(title.waitForExistence(timeout: 12), app.debugDescription)
    }

    @MainActor
    private func prepare(storefront: String = "TWN") throws -> (XCUIApplication, SKTestSession) {
        continueAfterFailure = false
        let english = storefront == "USA"
        let file = english ? "Plus-US" : "Plus"
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: file, withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: fixture)
        session.resetToDefaultState()
        session.storefront = storefront
        session.locale = Locale(identifier: english ? "en_US" : "zh_TW")
        session.disableDialogs = true
        session.clearTransactions()
        addTeardownBlock { session.clearTransactions() }

        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", english ? "(en)" : "(zh-Hant-TW)",
                               "-AppleLocale", english ? "en_US" : "zh_TW"]
        app.launch()
        openPlans(app, english: english)
        let monthly = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR label == %@", "Subscribe monthly", "訂閱月繳")).firstMatch
        XCTAssertTrue(monthly.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(monthly.isEnabled)
        return (app, session)
    }

    @MainActor
    private func verifyPurchase(storefront: String, annual: Bool) throws {
        let (app, session) = try prepare(storefront: storefront)
        let english = element(app, "Tonecraft Plus").exists
        let name = (storefront == "USA" ? "US" : "TW") + (annual ? "-annual" : "-monthly")
        let label = english
            ? (annual ? "Subscribe annually" : "Subscribe monthly")
            : (annual ? "訂閱年繳" : "訂閱月繳")
        for price in storefront == "USA" ? ["1.99", "19.99"] : ["60", "390", "690"] {
            XCTAssertTrue(app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", price)).firstMatch.exists,
                "Missing localized StoreKit price " + price)
        }
        photo("plus-paywall-" + name)
        hit(app, element(app, label))
        let active = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@",
            english ? "Plus active" : "Plus 使用中")).firstMatch
        if !active.waitForExistence(timeout: 25) { photo("diagnostic-purchase-" + name) }
        XCTAssertTrue(active.exists, app.debugDescription)
        let product = "com.yenhsiang.sightreadinggenerator.plus." + (annual ? "annual" : "monthly")
        XCTAssertTrue(session.allTransactions().contains { $0.productIdentifier == product })

        hit(app, element(app, english ? "Restore purchases" : "恢復購買"))
        XCTAssertTrue(element(app, english ? "Your Plus access was restored." : "已恢復 Plus。")
            .waitForExistence(timeout: 20), app.debugDescription)
        photo("plus-restored-" + name)

        app.terminate()
        app.launch()
        openPlans(app, english: english)
        XCTAssertTrue(active.waitForExistence(timeout: 25), app.debugDescription)
        photo("plus-relaunch-" + name)
    }

    @MainActor
    func testTaiwanMonthlyPurchaseRestoreAndRelaunch() throws {
        try verifyPurchase(storefront: "TWN", annual: false)
    }

    @MainActor
    func testTaiwanAnnualPurchaseRestoreAndRelaunch() throws {
        try verifyPurchase(storefront: "TWN", annual: true)
    }

    @MainActor
    func testUSMonthlyPurchaseRestoreAndRelaunch() throws {
        try verifyPurchase(storefront: "USA", annual: false)
    }

    @MainActor
    func testUSAnnualPurchaseRestoreAndRelaunch() throws {
        try verifyPurchase(storefront: "USA", annual: true)
    }

    @available(iOS 17.0, *)
    @MainActor
    func testPurchaseNetworkFailureCanBeRetried() async throws {
        let (app, session) = try prepare()
        try await session.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .purchase)
        let monthly = element(app, "訂閱月繳")
        hit(app, monthly)
        XCTAssertTrue(element(app, "無法連線至 App Store，請確認網路後再試。")
            .waitForExistence(timeout: 25), app.debugDescription)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Plus 使用中")).firstMatch.exists)
        XCTAssertTrue(monthly.isEnabled)
        photo("plus-network-recovery")
        try await session.setSimulatedError(nil, forAPI: .purchase)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        let remainingError = try await session.simulatedError(forAPI: .purchase)
        XCTAssertNil(remainingError)
        hit(app, monthly)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Plus 使用中")).firstMatch
            .waitForExistence(timeout: 25), app.debugDescription)
    }

    @available(iOS 17.0, *)
    @MainActor
    func testCancelledPurchaseCanBeRetried() async throws {
        let (app, session) = try prepare()
        try await session.setSimulatedError(.generic(.userCancelled), forAPI: .purchase)
        let monthly = element(app, "訂閱月繳")
        hit(app, monthly)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: monthly)
        await fulfillment(of: [ready], timeout: 20)
        XCTAssertFalse(element(app, "暫時無法完成，請稍後再試。").exists)
        try await session.setSimulatedError(nil, forAPI: .purchase)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        let remainingError = try await session.simulatedError(forAPI: .purchase)
        XCTAssertNil(remainingError)
        hit(app, monthly)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Plus 使用中")).firstMatch
            .waitForExistence(timeout: 25), app.debugDescription)
    }
}
