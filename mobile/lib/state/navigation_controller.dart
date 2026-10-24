import 'package:flutter_riverpod/flutter_riverpod.dart';

class NavigationController
    extends Notifier<int> {

  @override
  int build() => 0;

  void goTo(int index) {
    state = index;
  }
}

final navigationProvider =
    NotifierProvider<
        NavigationController,
        int>(
  NavigationController.new,
);