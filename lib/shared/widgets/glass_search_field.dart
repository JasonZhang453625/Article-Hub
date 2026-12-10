import 'package:flutter/material.dart';

import 'glass_surface.dart';

class GlassSearchField extends StatefulWidget {
  const GlassSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.clearLabel,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final String clearLabel;
  final ValueChanged<String> onChanged;

  @override
  State<GlassSearchField> createState() => _GlassSearchFieldState();
}

class _GlassSearchFieldState extends State<GlassSearchField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    const radius = BorderRadius.all(Radius.circular(24));
    return GlassSurface(
      borderRadius: radius,
      child: ValueListenableBuilder(
        valueListenable: widget.controller,
        builder: (context, value, _) => TextField(
          controller: widget.controller,
          focusNode: _focus,
          onChanged: widget.onChanged,
          decoration: InputDecoration(
            hintText: widget.hint,
            prefixIcon: const Icon(Icons.search_rounded),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            filled: false,
            focusedBorder: OutlineInputBorder(
              borderRadius: radius,
              borderSide: BorderSide(color: scheme.primary, width: 1.5),
            ),
            contentPadding: const EdgeInsets.symmetric(vertical: 16),
            suffixIcon: AnimatedSwitcher(
              duration: reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              switchInCurve: Curves.easeOutBack,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) =>
                  ScaleTransition(scale: animation, child: child),
              child: value.text.isEmpty
                  ? const SizedBox.shrink(key: ValueKey('clear-hidden'))
                  : IconButton(
                      key: const ValueKey('clear-search'),
                      tooltip: widget.clearLabel,
                      onPressed: () {
                        if (widget.controller.text.isEmpty) return;
                        widget.controller.clear();
                        widget.onChanged('');
                        _focus.requestFocus();
                      },
                      icon: GlassSurface(
                        tone: GlassTone.clear,
                        child: const Padding(
                          padding: EdgeInsets.all(6),
                          child: Icon(Icons.close_rounded, size: 16),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
