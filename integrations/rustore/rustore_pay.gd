extends RefCounted
## Optional RuStore Godot Pay 11.3.0 adapter. See docs/rustore.md.
signal receipts(confirmed: Dictionary)
signal synced(amounts: Dictionary)
signal failed
const TYPE := ERuStorePayProductType.Item.NON_CONSUMABLE_PRODUCT
var client
var catalog := []
var missing: Array[RuStorePayProductId] = []
var state := ""

func _init(pay_client = RuStoreGodotPayClient.get_instance()) -> void:
    client = pay_client
    client.on_get_purchases_success.connect(_purchases)
    client.on_get_purchases_failure.connect(_error)
    client.on_get_purchase_availability_success.connect(_availability)
    client.on_get_purchase_availability_failure.connect(_error)
    client.on_get_products_success.connect(_products)
    client.on_get_products_failure.connect(_error)
    client.on_purchase_success.connect(_paid)
    client.on_purchase_failure.connect(_purchase_error)

func sync(ids: Array) -> void:
    catalog = ids
    state = "restore"
    client.get_purchases(TYPE, ERuStorePayPurchaseStatusFilter.Item.CONFIRMED)

func _purchases(items: Array) -> void:
    if state != "restore":
        return
    var confirmed := {}
    for item in items:
        if not item is RuStorePayProductPurchase or item.productType != TYPE:
            continue
        if item.productId == null or not item.productId.value in catalog:
            continue
        if item.status == ERuStorePayProductPurchaseStatus.Item.CONFIRMED:
            confirmed[item.productId.value] = true
            if item.acknowledgementState == ERuStorePayAcknowledgementState.Item.PENDING and item.purchaseId != null:
                client.update_acknowledgement_state(item.purchaseId, ERuStorePayAcknowledgementState.Item.ACKNOWLEDGED)
    receipts.emit(confirmed)
    missing.clear()
    for id in catalog:
        if not confirmed.has(id):
            missing.append(RuStorePayProductId.new(id))
    if missing.is_empty():
        state = ""
        synced.emit({})
        return
    state = "availability"
    client.get_purchase_availability()

func _availability(result) -> void:
    if state != "availability":
        return
    if not result.isAvailable:
        state = ""
        synced.emit({})
        return
    state = "products"
    client.get_products(missing)

func _products(items: Array) -> void:
    if state != "products":
        return
    state = ""
    var prices := {}
    for item in items:
        if item.type == TYPE and item.productId != null and item.productId.value in catalog and item.amountLabel != null:
            prices[item.productId.value] = item.amountLabel.value
    synced.emit(prices)

func buy(id: String) -> void:
    state = "buy"
    var params := RuStorePayProductPurchaseParams.new(RuStorePayProductId.new(id))
    client.purchase(params, ERuStorePayPreferredPurchaseType.Item.ONE_STEP)

func _paid(_result) -> void:
    if state == "buy":
        # A payment callback alone must never grant an entitlement.
        sync(catalog)

func _purchase_error(_id, error) -> void:
    _error(error)

func _error(_reason) -> void:
    state = ""
    failed.emit()
