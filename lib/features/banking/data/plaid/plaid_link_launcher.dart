import 'dart:async';

import 'package:plaid_flutter/plaid_flutter.dart';

import 'plaid_connector.dart';

/// [PlaidLinkLauncher] backed by the native Plaid Link SDK (`plaid_flutter`).
class NativePlaidLinkLauncher implements PlaidLinkLauncher {
  const NativePlaidLinkLauncher();

  @override
  Future<PlaidLinkResult> open(String linkToken) async {
    final done = Completer<PlaidLinkResult>();
    late final StreamSubscription<LinkSuccess> onSuccess;
    late final StreamSubscription<LinkExit> onExit;
    void finish(PlaidLinkResult r) {
      if (!done.isCompleted) done.complete(r);
      onSuccess.cancel();
      onExit.cancel();
    }

    onSuccess = PlaidLink.onSuccess.listen(
      (e) => finish(
        PlaidLinkSuccess(
          publicToken: e.publicToken,
          institutionName: e.metadata.institution?.name,
          institutionId: e.metadata.institution?.id,
        ),
      ),
    );
    onExit = PlaidLink.onExit.listen(
      (e) => finish(PlaidLinkExit(message: e.error?.displayMessage ?? e.error?.message)),
    );
    await PlaidLink.create(configuration: LinkTokenConfiguration(token: linkToken));
    await PlaidLink.open();
    return done.future;
  }
}
