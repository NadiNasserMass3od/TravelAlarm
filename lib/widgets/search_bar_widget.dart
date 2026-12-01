import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class CustomSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final Function(String) onSearch;

  const CustomSearchBar({
    required this.controller,
    required this.onSearch,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 2),
      decoration: BoxDecoration(
        color: BrandColors.surface,
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: BrandColors.midnight.withValues(alpha: 0.12),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        textAlignVertical: TextAlignVertical.center,
        cursorColor: BrandColors.midnight,
        style: TextStyle(
          color: BrandColors.midnight,
          fontSize: 15,
        ),
        decoration: InputDecoration(
          hintText: "ابحث عن وجهتك...",
          hintStyle: TextStyle(
            color: BrandColors.midnight.withValues(alpha: 0.45),
          ),
          filled: false,
          fillColor: Colors.transparent,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          suffixIcon: IconButton(
            icon: Icon(
              Icons.search,
              color: BrandColors.midnight.withValues(alpha: 0.75),
            ),
            onPressed: () => onSearch(controller.text),
          ),
        ),
        onSubmitted: onSearch,
      ),
    );
  }
}
