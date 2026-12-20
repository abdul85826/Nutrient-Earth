import 'package:flutter/material.dart';

/// Android/system-back priority helper (shared by host/workspace/profile):
/// step 1 of the back stack — dismiss the keyboard when a text field has
/// focus. Returns true when the back press was consumed by this step.
bool dismissKeyboardIfVisible() {
  final focus = FocusManager.instance.primaryFocus;
  if (focus == null || !focus.hasFocus) return false;
  // After a field is unfocused, primary focus falls back to the enclosing
  // FocusScopeNode, whose subtree still contains the field — that must not
  // count as "keyboard visible" again.
  if (focus is FocusScopeNode) return false;
  final context = focus.context;
  if (context == null) return false;
  // A TextField's primary focus node is attached to the Focus widget that
  // wraps its EditableText, so check the focused subtree (and ancestors)
  // for an EditableText rather than only the node's own widget.
  var found = context.widget is EditableText ||
      context.findAncestorWidgetOfExactType<EditableText>() != null;
  if (!found) {
    void visit(Element element) {
      if (found) return;
      if (element.widget is EditableText) {
        found = true;
        return;
      }
      element.visitChildElements(visit);
    }

    context.visitChildElements(visit);
  }
  if (found) {
    focus.unfocus();
    return true;
  }
  return false;
}

/// Global back-priority step 1 for modal routes (bottom sheets and text
/// dialogs): a system/browser Back press first dismisses the keyboard when
/// a text field has focus; the next press pops the route (which for sheets
/// and confirmation dialogs is the cancel/dismiss path). Route-level
/// PopScopes (workspace/profile/host) apply the same priority before
/// popping or navigating to a parent route.
class KeyboardFirstPopScope extends StatelessWidget {
  final Widget child;

  const KeyboardFirstPopScope({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (dismissKeyboardIfVisible()) return;
        // Imperative pop (not maybePop): maybePop would re-consult this
        // PopScope's doNotPop disposition and recurse. pop() bypasses the
        // disposition, delivers the original result, and re-invokes this
        // callback with didPop=true, which returns immediately above.
        Navigator.of(context).pop(result);
      },
      child: child,
    );
  }
}
