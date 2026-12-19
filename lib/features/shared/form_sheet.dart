// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

import 'app_spacing.dart';

Future<T?> showFormSheet<T>(
  BuildContext context,
  Widget child, {
  bool enableDrag = true,
}) {
  FocusScope.of(context).unfocus();
  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    enableDrag: enableDrag,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.page),
          child: child,
        ),
      ),
    ),
  );
}
