import 'package:flutter/material.dart';

import '../../core/workflow_models.dart';

/// A read-only graph of task states. The accompanying task list exposes the same
/// information and job links to keyboard and screen-reader users.
class WorkflowRunGraph extends StatelessWidget {
  const WorkflowRunGraph({
    super.key,
    required this.tasks,
    required this.states,
  });
  final List<WorkflowTask> tasks;
  final List<WorkflowTaskRun> states;

  @override
  Widget build(BuildContext context) {
    final positions = <String, Offset>{};
    final pending = [...tasks];
    var column = 0;
    while (pending.isNotEmpty) {
      var ready = pending
          .where((t) => t.dependsOn.every(positions.containsKey))
          .toList();
      if (ready.isEmpty) ready = [pending.first];
      for (var row = 0; row < ready.length; row++) {
        final task = ready[row];
        positions[task.id] = Offset(12 + column * 190, 12 + row * 78);
        pending.remove(task);
      }
      column++;
    }
    const cardSize = Size(162, 62);
    final width = positions.values.fold<double>(
      0,
      (v, p) => p.dx + 174 > v ? p.dx + 174 : v,
    );
    final height = positions.values.fold<double>(
      0,
      (v, p) => p.dy + 74 > v ? p.dy + 74 : v,
    );
    final colors = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 320),
      child: SingleChildScrollView(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _Connections(
                      tasks,
                      positions,
                      cardSize,
                      colors.outline,
                    ),
                  ),
                ),
                for (final task in tasks)
                  Positioned(
                    left: positions[task.id]!.dx,
                    top: positions[task.id]!.dy,
                    width: cardSize.width,
                    height: cardSize.height,
                    child: Card(
                      child: Center(
                        child: Text(
                          '${task.id}\n${states.where((s) => s.taskId == task.id).firstOrNull?.state ?? 'Waiting'}',
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Connections extends CustomPainter {
  _Connections(this.tasks, this.positions, this.cardSize, this.color);
  final List<WorkflowTask> tasks;
  final Map<String, Offset> positions;
  final Size cardSize;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (final task in tasks) {
      final end = positions[task.id]!;
      for (final dep in task.dependsOn) {
        final start = positions[dep];
        if (start != null) {
          canvas.drawLine(
            start + Offset(cardSize.width, cardSize.height / 2),
            end + Offset(0, cardSize.height / 2),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Connections oldDelegate) => true;
}
