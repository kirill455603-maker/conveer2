extends SceneTree
## Run in a project with the official SDK scripts installed, no Android or payments required.
const Adapter = preload("res://scripts/rustore_pay.gd")
const Depot = preload("res://scripts/depot.gd")

class Client:
    signal on_get_purchases_success(items)
    signal on_get_purchases_failure(error)
    signal on_get_purchase_availability_success(result)
    signal on_get_purchase_availability_failure(error)
    signal on_get_products_success(products)
    signal on_get_products_failure(error)
    signal on_purchase_success(result)
    signal on_purchase_failure(id, error)
    var receipts := []
    var purchases := 0
    var checks := 0
    var acknowledgements := 0

    func get_purchases(type, status):
        assert(type == Adapter.TYPE and status == ERuStorePayPurchaseStatusFilter.Item.CONFIRMED)
        checks += 1
        on_get_purchases_success.emit(receipts)

    func get_purchase_availability():
        var result := RuStorePayGetPurchaseAvailabilityResult.new()
        result.isAvailable = true
        on_get_purchase_availability_success.emit(result)

    func get_products(ids: Array[RuStorePayProductId]):
        var item := RuStorePayProduct.new()
        item.type = Adapter.TYPE
        item.productId = ids[0]
        item.amountLabel = RuStorePayAmountLabel.new("99 ₽")
        on_get_products_success.emit([item])

    func purchase(params: RuStorePayProductPurchaseParams, type):
        assert(params.productId.value == Depot.PRODUCT and type == ERuStorePayPreferredPurchaseType.Item.ONE_STEP)
        purchases += 1

    func update_acknowledgement_state(id, state):
        assert(id.value == "test" and state == ERuStorePayAcknowledgementState.Item.ACKNOWLEDGED)
        acknowledgements += 1

func _initialize():
    var client := Client.new()
    var depot := Depot.new("user://test_pay.cfg")
    depot.attach(Adapter.new(client))
    assert(depot.price == "99 ₽" and not depot.owned)
    depot.buy()
    depot.buy()
    assert(client.purchases == 1 and depot.busy)
    client.on_purchase_failure.emit(null,null)
    assert(not depot.busy and not depot.owned)
    depot.restore()
    depot.buy()
    client.on_purchase_success.emit(RuStorePayProductPurchaseResult.new())
    assert(client.checks == 3 and not depot.owned)
    var item := RuStorePayProductPurchase.new()
    item.productId = RuStorePayProductId.new("another")
    item.productType = Adapter.TYPE
    item.status = ERuStorePayProductPurchaseStatus.Item.CONFIRMED
    item.purchaseId = RuStorePayPurchaseId.new("test")
    item.acknowledgementState = ERuStorePayAcknowledgementState.Item.PENDING
    client.receipts = [item]
    depot.restore()
    assert(not depot.owned)
    item.productId = RuStorePayProductId.new(Depot.PRODUCT)
    item.status = ERuStorePayProductPurchaseStatus.Item.PAID
    depot.restore()
    assert(not depot.owned)
    item.status = ERuStorePayProductPurchaseStatus.Item.CONFIRMED
    depot.restore()
    assert(depot.owned and depot.price.is_empty() and client.acknowledgements == 1)
    item.status = ERuStorePayProductPurchaseStatus.Item.REFUNDED
    depot.restore()
    assert(not depot.owned)
    print("PASS: RuStore adapter / simulated client")
    quit()
