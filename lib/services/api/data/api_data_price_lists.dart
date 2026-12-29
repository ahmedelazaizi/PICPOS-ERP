// ApiDataHandler - price lists endpoints (design 203, ب3). Rules live in
// `PriceListAdminService`, shared with the local repository.
//
//  GET    /api/price-lists             live lists with their item counts
//  GET    /api/price-lists/<id>/items  prices beside the item's own price
//  POST   /api/price-lists             create
//  PUT    /api/price-lists/<id>        change the keys that were sent
//  DELETE /api/price-lists/<id>        soft, with its prices
//  POST   /api/price-list-items        set one price (item, unit, min quantity)
//  DELETE /api/price-list-items/<id>   soft
part of '../api_data_handler.dart';

extension ApiDataPriceListRoutes on ApiDataHandler {
  PriceListAdminService get _priceLists => PriceListAdminService(db);

  Future<Response> _priceListReply(
      String failure, Future<Response> Function() run) async {
    try {
      return await run();
    } on PriceListFailure catch (e) {
      return jsonResponse({'success': false, 'error': e.message, 'code': e.code},
          statusCode: e.status ?? 500);
    } on FormatException {
      return jsonResponse(
          {'success': false, 'error': 'invalid_body', 'code': 'invalid_body'},
          statusCode: 400);
    } catch (e, st) {
      return ApiErrors.fail(e, failure, st: st);
    }
  }

  Future<Map<String, dynamic>> _priceListBody(Request request) async =>
      switch (json.decode(await request.readAsString())) {
        final Map<String, dynamic> body => body,
        _ => throw const FormatException('body'),
      };

  Future<Response> getPriceLists(Request request) async {
    final denied = await ApiUserCtx.requirePermission(
        request, db, PermissionCodes.priceListsManage);
    if (denied != null) return denied;
    return _priceListReply('Failed to read price lists',
        () async => jsonResponse({'lists': await _priceLists.lists()}));
  }

  Future<Response> getPriceListItems(Request request, String id) async {
    final denied = await ApiUserCtx.requirePermission(
        request, db, PermissionCodes.priceListsManage);
    if (denied != null) return denied;
    return _priceListReply(
        'Failed to read price list items',
        () async => jsonResponse(
            {'items': await _priceLists.items(int.tryParse(id) ?? 0)}));
  }

  Future<Response> postPriceList(Request request) async {
    final denied = await ApiUserCtx.requirePermission(
        request, db, PermissionCodes.priceListsManage);
    if (denied != null) return denied;
    return _priceListReply(
        'Failed to create price list',
        () => ApiHandlerBase.withBroadcast(
              endpointLabel: 'postPriceList',
              tables: const {'price_lists'},
              body: () async {
                final saved = await _priceLists.createList(
                    ApiUserCtx.userIdOf(request)!,
                    await _priceListBody(request));
                return jsonResponse({
                  'success': true,
                  'id': saved.id,
                  'global_id': saved.globalId,
                });
              },
            ));
  }

  Future<Response> putPriceList(Request request, String id) async {
    final denied = await ApiUserCtx.requirePermission(
        request, db, PermissionCodes.priceListsManage);
    if (denied != null) return denied;
    return _priceListReply(
        'Failed to update price list',
        () => ApiHandlerBase.withBroadcast(
              endpointLabel: 'putPriceList',
              tables: const {'price_lists'},
              body: () async {
                await _priceLists.updateList(ApiUserCtx.userIdOf(request)!,
                    int.tryParse(id) ?? 0, await _priceListBody(request));
                return jsonResponse({'success': true});
              },
            ));
  }

  Future<Response> deletePriceList(Request request, String id) async {
    final denied = await ApiUserCtx.requirePermission(
        request, db, PermissionCodes.priceListsManage);
    if (denied != null) return denied;
    return _priceListReply(
        'Failed to delete price list',
        () => ApiHandlerBase.withBroadcast(
              endpointLabel: 'deletePriceList',
              tables: const {'price_lists', 'price_list_items'},
              body: () async {
                await _priceLists.deleteList(
                    ApiUserCtx.userIdOf(request)!, int.tryParse(id) ?? 0);
                return jsonResponse({'success': true});
              },
            ));
  }

  Future<Response> postPriceListItem(Request request) async {
    final denied = await ApiUserCtx.requirePermission(
        request, db, PermissionCodes.priceListsManage);
    if (denied != null) return denied;
    return _priceListReply(
        'Failed to set price list item',
        () => ApiHandlerBase.withBroadcast(
              endpointLabel: 'postPriceListItem',
              tables: const {'price_list_items'},
              body: () async {
                final saved = await _priceLists.saveItem(
                    ApiUserCtx.userIdOf(request)!,
                    await _priceListBody(request));
                return jsonResponse({
                  'success': true,
                  'id': saved.id,
                  'global_id': saved.globalId,
                });
              },
            ));
  }

  Future<Response> deletePriceListItem(Request request, String id) async {
    final denied = await ApiUserCtx.requirePermission(
        request, db, PermissionCodes.priceListsManage);
    if (denied != null) return denied;
    return _priceListReply(
        'Failed to delete price list item',
        () => ApiHandlerBase.withBroadcast(
              endpointLabel: 'deletePriceListItem',
              tables: const {'price_list_items'},
              body: () async {
                await _priceLists.deleteItem(
                    ApiUserCtx.userIdOf(request)!, int.tryParse(id) ?? 0);
                return jsonResponse({'success': true});
              },
            ));
  }
}
