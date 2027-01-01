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
        var products := []
        for id in ids:
            var item := RuStorePayProduct.new()
            item.type = Adapter.TYPE
            item.productId = id
            item.amountLabel = RuStorePayAmountLabel.new("99 ₽")
            products.append(item)
        on_get_products_success.emit(products)

    func purchase(params: RuStorePayProductPurchaseParams, type):
        assert(params.productId.value in Depot.PRODUCTS and type == ERuStorePayPreferredPurchaseType.Item.ONE_STEP)
        purchases += 1

    func update_acknowledgement_state(id, state):
        assert(id.value == "test" and state == ERuStorePayAcknowledgementState.Item.ACKNOWLEDGED)
        acknowledgements += 1

func _initialize():
    var client := Client.new()
    var depot := Depot.new("user://test_pay.cfg")
    depot.attach(Adapter.new(client))
    assert(depot.price(Depot.PRODUCT) == "99 ₽" and not depot.owns(Depot.PRODUCT))
    depot.buy()
    depot.buy()
    assert(client.purchases == 1 and depot.busy)
    client.on_purchase_failure.emit(null,null)
    assert(not depot.busy and not depot.owns(Depot.PRODUCT))
    depot.restore()
    depot.buy()
    client.on_purchase_success.emit(RuStorePayProductPurchaseResult.new())
    assert(client.checks == 3 and not depot.owns(Depot.PRODUCT))
    var item := RuStorePayProductPurchase.new()
    item.productId = RuStorePayProductId.new("another")
    item.productType = Adapter.TYPE
    item.status = ERuStorePayProductPurchaseStatus.Item.CONFIRMED
    item.purchaseId = RuStorePayPurchaseId.new("test")
    item.acknowledgementState = ERuStorePayAcknowledgementState.Item.PENDING
    client.receipts = [item]
    depot.restore()
    assert(not depot.owns(Depot.PRODUCT))
    item.productId = RuStorePayProductId.new(Depot.PRODUCT)
    item.status = ERuStorePayProductPurchaseStatus.Item.PAID
    depot.restore()
    assert(not depot.owns(Depot.PRODUCT))
    item.status = ERuStorePayProductPurchaseStatus.Item.CONFIRMED
    depot.restore()
    assert(depot.owns(Depot.PRODUCT) and depot.price(Depot.PRODUCT).is_empty() and client.acknowledgements == 1)
    depot.buy(Depot.REMOVE_ADS)
    var other := RuStorePayProductPurchase.new()
    other.productId = RuStorePayProductId.new(Depot.REMOVE_ADS)
    other.productType = Adapter.TYPE
    other.status = ERuStorePayProductPurchaseStatus.Item.CONFIRMED
    client.receipts.append(other)
    client.on_purchase_success.emit(RuStorePayProductPurchaseResult.new())
    assert(depot.owns(Depot.PRODUCT) and depot.owns(Depot.REMOVE_ADS))
    other.status = ERuStorePayProductPurchaseStatus.Item.REFUNDED
    depot.restore()
    assert(depot.owns(Depot.PRODUCT) and not depot.owns(Depot.REMOVE_ADS))
    item.status = ERuStorePayProductPurchaseStatus.Item.REFUNDED
    depot.restore()
    assert(not depot.owns(Depot.PRODUCT))
    print("PASS: RuStore adapter / simulated client")
    quit()
