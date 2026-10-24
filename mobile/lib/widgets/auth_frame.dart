import 'package:flutter/material.dart';

import 'fc_ui.dart';

class AuthFrame extends StatelessWidget {
  final Widget child;
  final String? title;
  const AuthFrame({super.key, required this.child, this.title});
  @override
  Widget build(BuildContext context) => FcBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: title == null ? null : AppBar(title: Text(title!)),
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      );
}
