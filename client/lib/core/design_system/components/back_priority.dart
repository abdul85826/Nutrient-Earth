import 'package:flutter/material.dart';

/// Android/system-back priority helper (shared by host/workspace/profile):
/// step 1 of the back stack — dismiss the keyboard when a text field has
/// focus. Returns true when the back press was consumed by this step.
bool dismissKeyboardIfVisible() {
  final focus = FocusManager.instance.primaryFocus;
  if (focus == null) return false;
  final context = focus.context;
  if (context != null && context.widget is EditableText) {
    focus.unfocus();
    return true;
  }
  return false;
}
