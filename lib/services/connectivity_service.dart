import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

class ConnectivityService {
  ConnectivityService._();

  static final ConnectivityService instance = ConnectivityService._();

  final Connectivity _connectivity = Connectivity();

  StreamSubscription<List<ConnectivityResult>>? _subscription;

  ConnectivityResult _currentResult = ConnectivityResult.none;

  ConnectivityResult get currentResult => _currentResult;

  bool get hasNetworkConnection => _currentResult != ConnectivityResult.none;

  //======================================================
  // CONVERT CONNECTIVITY RESULTS
  //======================================================

  ConnectivityResult _getPrimaryResult(List<ConnectivityResult> results) {
    if (results.contains(ConnectivityResult.wifi)) {
      return ConnectivityResult.wifi;
    }

    if (results.contains(ConnectivityResult.mobile)) {
      return ConnectivityResult.mobile;
    }

    if (results.contains(ConnectivityResult.ethernet)) {
      return ConnectivityResult.ethernet;
    }

    if (results.contains(ConnectivityResult.vpn)) {
      return ConnectivityResult.vpn;
    }

    if (results.contains(ConnectivityResult.bluetooth)) {
      return ConnectivityResult.bluetooth;
    }

    return ConnectivityResult.none;
  }

  //======================================================
  // CHECK CONNECTION
  //======================================================

  Future<ConnectivityResult> checkConnection() async {
    try {
      final results = await _connectivity.checkConnectivity();

      _currentResult = _getPrimaryResult(results);

      return _currentResult;
    } catch (e) {
      _currentResult = ConnectivityResult.none;
      return _currentResult;
    }
  }

  //======================================================
  // START LISTENING
  //======================================================

  void startListening(void Function(ConnectivityResult result) onChanged) {
    _subscription?.cancel();

    // Get current connection immediately.
    checkConnection().then((result) {
      onChanged(result);
    });

    _subscription = _connectivity.onConnectivityChanged.listen(
      (results) {
        final newResult = _getPrimaryResult(results);

        // Prevent duplicate callbacks.
        if (newResult == _currentResult) {
          return;
        }

        _currentResult = newResult;

        onChanged(_currentResult);
      },
      onError: (error) {
        _currentResult = ConnectivityResult.none;
        onChanged(_currentResult);
      },
    );
  }

  //======================================================
  // STOP LISTENING
  //======================================================

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}
