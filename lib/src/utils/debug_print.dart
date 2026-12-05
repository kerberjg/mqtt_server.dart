const bool isAotCompiled = bool.fromEnvironment('dart.vm.product');

void debugPrint(String message) {
  if (!isAotCompiled) {
    print(message);
  }
}
