# Flutter Seat Planner

已按你的需求重建为 Flutter 基础工程，包含：

- Excel 导入（`.xlsx`）
- 按你的表头规则识别（姓名/排名/固定科目优先，忽略班名，总分兜底）
- 自动排座基础算法
- 座位网格展示

## 运行步骤

1. 先安装 Flutter SDK，并确保 `flutter` 在系统 PATH 中可用。
2. 在该目录执行：

```bash
flutter pub get
flutter run
```

## 当前目录

- `lib/models/student_models.dart`：学生/座位数据模型
- `lib/services/excel_import_service.dart`：Excel 解析逻辑
- `lib/algorithm/seat_arranger.dart`：排座算法骨架
- `lib/screens/home_page.dart`：首页与导入/排座交互
- `lib/main.dart`：应用入口

## 说明

当前环境未检测到可用 `flutter` 命令，所以我采用手动重建工程骨架方式。  
你本机安装 Flutter 后可直接在此目录执行 `flutter pub get`。若缺少原生平台目录，可执行：

```bash
flutter create .
```

该命令会补齐 Android/iOS 等平台工程文件，不会覆盖你现在的 `lib` 业务代码。
