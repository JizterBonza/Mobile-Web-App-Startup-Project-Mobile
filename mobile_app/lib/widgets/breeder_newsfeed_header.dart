import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class BreederNewsfeedHeader extends StatelessWidget {
  const BreederNewsfeedHeader({
    super.key,
    required this.actionLabel,
    this.onAction,
  });

  final String actionLabel;
  final VoidCallback? onAction;

  static const _title = 'KLASRUM';
  static const _logoSize = 18.0;
  static const _gap = 8.0;
  static const _buttonPadding = 11.0;
  static const _buttonGap = 5.0;
  static const _personSize = 14.0;
  static const _chevronSize = 15.0;
  static const _buttonInk = Color(0xFF4056A1);
  static const _buttonStyle = TextStyle(
    color: _buttonInk,
    fontSize: 12,
    fontWeight: FontWeight.w500,
  );

  @override
  Widget build(BuildContext context) {
    final titleStyle = TextStyle(
      fontSize: 19,
      fontWeight: FontWeight.w800,
      height: 1.1,
      color: Colors.grey[900],
      letterSpacing: 0.4,
    );
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgPicture.asset(
              'assets/icons/klasrum-icon.svg',
              width: _logoSize,
              height: _logoSize,
              fit: BoxFit.contain,
            ),
            const SizedBox(width: _gap),
            Flexible(child: Text(_title, style: titleStyle)),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          'Learn with Klasmeyt',
          style: TextStyle(
            fontSize: 15,
            height: 1.2,
            color: Colors.grey[600],
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
      child: onAction == null
          ? heading
          : LayoutBuilder(builder: (context, constraints) {
              final button = _buildButton();
              final titleWidth =
                  _logoSize + _gap + _textWidth(context, _title, titleStyle);
              final buttonWidth = 2 * (_buttonPadding + _buttonGap) +
                  _personSize +
                  _chevronSize +
                  _textWidth(context, actionLabel, _buttonStyle);
              if (titleWidth + _gap + buttonWidth > constraints.maxWidth) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    heading,
                    const SizedBox(height: _gap),
                    Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: button),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: heading),
                  const SizedBox(width: _gap),
                  button,
                ],
              );
            }),
    );
  }

  double _textWidth(BuildContext context, String label, TextStyle style) =>
      TextPainter.computeWidth(
        text: TextSpan(
          text: label,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      );

  Widget _buildButton() {
    const shape = StadiumBorder();
    return Material(
      color: const Color(0xE6FFFFFF),
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onAction,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: _buttonPadding,
            vertical: 8,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.person, size: _personSize, color: _buttonInk),
              const SizedBox(width: _buttonGap),
              Flexible(child: Text(actionLabel, style: _buttonStyle)),
              const SizedBox(width: _buttonGap),
              const Icon(Icons.chevron_right,
                  size: _chevronSize, color: _buttonInk),
            ],
          ),
        ),
      ),
    );
  }
}
