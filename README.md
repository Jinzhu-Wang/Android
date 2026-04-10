# 教师排座助手

这是一个基于 Flutter 的教师排座工具，用于导入学生成绩数据、配置教室座位、自动生成排座结果，并支持固定座位、特殊约束、手动换座和结果导出。

## 主要功能

- 导入 `.xlsx` 学生成绩表。
- 自动识别姓名、排名/名次、总分以及各科成绩列。
- 配置教室行列数，并可将部分座位标记为不可用。
- 设置固定座位，将指定学生绑定到指定座位。
- 添加学生间特殊约束：
  - 必须相邻
  - 不能相邻
  - 必须同桌
  - 必须前后排
  - 避免同桌
  - 避免前后排
- 配置排座方案：
  - 不分组
  - 自定义分组
  - 优生带帮扶
  - 学科优势互补
  - 同桌名次差阈值
- 自动排座并显示规则诊断。
- 手动换座，并校验是否破坏当前约束。
- 导出座位图图片或 CSV。

## Excel 表格要求

导入文件格式为 `.xlsx`。当前会读取第一个工作表，并要求至少包含表头和一行学生数据。

可识别的关键表头：

- 姓名列：`姓名`、`name`、`学生`
- 排名列：`排名`、`rank`、`名次`
- 总分列：`总分`、`总成绩`、`总计`

未被识别为班级信息、姓名、排名、总分等固定字段的列，会按学科成绩列处理。当前算法会优先使用 `总分` 作为学生总成绩；如果没有总分，则累加各科成绩；如果成绩不可用，再使用排名做兜底排序。

## 项目结构

- `lib/main.dart`：应用入口。
- `lib/models/student_models.dart`：学生、成绩、座位、教室布局等基础模型。
- `lib/services/excel_import_service.dart`：Excel 文件解析与学生数据导入。
- `lib/algorithm/seat_arranger.dart`：排座算法入口与规则检查。
- `lib/algorithm/core/`：排座配置、约束模型、座位工具、成绩计算工具。
- `lib/algorithm/grouping/`：座位分组模式。
- `lib/algorithm/pairing/`：学生搭配策略。
- `lib/algorithm/constraints/`：固定座位、小组均衡、名次差、特殊规则等优化器。
- `lib/screens/home_page.dart`：首页流程、页面状态和主要交互。
- `lib/screens/widgets/seat_grid_widgets.dart`：座位图、图例和诊断展示组件。
- `test/seat_arranger_test.dart`：排座算法相关测试。
- `test/widget_test.dart`：首页基础渲染测试。

## 运行

先安装 Flutter SDK，并确保 `flutter` 在系统 PATH 中可用。

```bash
flutter pub get
flutter run
```

运行测试：

```bash
flutter test
```

## 当前说明

项目当前仍处于持续重构阶段。排座算法、Excel 导入和基础导出已经具备，但页面状态仍主要集中在 `home_page.dart` 中。后续可继续拆分 ViewModel/Controller、导出服务、学生数据仓库和更清晰的数据模型。
