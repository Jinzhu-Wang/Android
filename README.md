# 教师排座助手（Flutter）

## 1. 项目简介

教师排座助手是一个面向班级座位编排场景的 Flutter 应用。它把学生成绩、排名、教室座位布局、固定座位和学生关系约束组合起来，生成一个可检查、可微调、可导出的排座结果。

典型使用流程如下：

1. 教师从 Excel 导入学生名单、排名、总分和各科成绩。
2. 配置教室行列数，并标记不可用座位。
3. 选择排座策略，按需要设置固定座位和特殊约束。
4. 执行自动排座，查看规则诊断和结果分析。
5. 如有需要，手动换座微调。
6. 导出图片或 CSV 作为最终座位表。

这个项目不是展示型应用，而是一个规则驱动的排座工具。README 的重点是说明业务规则、算法流程、数据结构和当前代码组织方式。

## 2. 核心功能概览

### 数据导入

- 做了什么：通过 `ExcelImportService` 读取 `.xlsx` 文件第一个工作表，识别姓名、排名、总分和学科成绩列，生成 `Student` 列表。
- 为什么需要：排座逻辑依赖学生身份、成绩和排名进行强弱搭配、学科互补、名次差控制和结果诊断。

### 排座配置

- 做了什么：配置教室行列数、不可用座位、分组模式、搭配策略、同桌名次差阈值和自定义分组。
- 为什么需要：真实教室通常存在空位、过道、单人位、边角位等结构限制，算法必须在真实座位边界内工作。

### 排座算法

- 做了什么：`SeatArranger` 负责预处理固定座位、整理可用座位、构建学生画像、按策略配对、分配座位，并调用约束优化器做局部优化。
- 为什么需要：排座不是简单排序填空，而是同时满足“固定位置、关系约束、名次差、分组均衡、同桌策略”的组合问题。

### 约束规则

- 做了什么：支持固定座位和学生两两关系约束，包括必须相邻、不能相邻、必须同桌、必须前后排、避免同桌、避免前后排。
- 为什么需要：老师往往需要表达视力、行为管理、帮扶、冲突隔离等现实要求。

### 手动调整

- 做了什么：支持在自动排座后进入手动换座模式，选中两名学生交换座位，并在换座前重新检查规则。
- 为什么需要：自动排座解决的是大部分规则，老师仍然需要保留最后的人工判断权。

### 导出结果

- 做了什么：支持导出座位图图片和 CSV；导出前会提醒空结果、未安排学生、未满足规则和当前仍在编辑状态。
- 为什么需要：方便打印、存档、转发给班干部或在家校沟通中使用。

## 3. 业务流程

### 1. 导入数据

- 输入：用户选择的 `.xlsx` 文件路径。
- 输出：`List<Student>`。
- 关键状态变化：导入成功后会清空旧排座结果、固定座位、特殊约束、自定义分组和当前布局配置状态。
- 可能失败：
  - 未选择文件
  - 文件路径为空
  - Excel 没有有效工作表
  - 无法识别姓名列
  - 没有任何可用学生数据
  - 文件解析异常

### 2. 数据解析

- 输入：Excel 表头和数据行。
- 输出：包含 `id / name / scores / rank` 的学生对象。
- 关键状态变化：
  - 如果没有显式排名，导入逻辑会根据总分或各科总和补排名。
  - 总分与学科成绩都会保留在 `scores` 中。
- 可能失败：
  - 姓名为空的行会被跳过
  - 无法解析为数字的成绩会被忽略
  - 缺少必要字段会抛出 `ExcelImportException`

### 3. 配置教室

- 输入：教室行数、列数、不可用座位。
- 输出：`ClassroomLayout`。
- 关键状态变化：
  - 配置成功后进入“布局已配置”状态
  - 行列缩小时，会清理越界的不可用座位和越界的自定义分组座位
- 可能失败：
  - 行列数为空
  - 行列数不是正整数

### 4. 设置规则

- 输入：
  - 固定座位
  - 特殊约束
  - 分组模式
  - 搭配策略
  - 名次差阈值
  - 自定义分组
- 输出：
  - 固定座位映射
  - `List<StudentPairConstraint>`
  - `ArrangeConfig`
- 关键状态变化：
  - 固定座位会锁定学生和目标座位
  - 自定义分组会影响座位分组和组间均衡
  - 特殊约束会参与排座前校验、排座后优化和规则诊断
- 可能失败：
  - 在编辑模式下尝试进入其他互斥操作
  - 自定义分组模式下未设置分组
  - 约束冲突

### 5. 执行排座

- 输入：学生列表、教室布局、固定座位、特殊约束、排座配置。
- 输出：`List<SeatingAssignment>`。
- 关键状态变化：
  - 更新 `_assignments`
  - 退出手动换座模式
  - 清空上一次可撤销换座记录
- 可能失败：
  - 没有学生
  - 布局未配置
  - 当前仍处于某种编辑状态
  - 可用座位少于学生人数
  - 自定义分组为空
  - 排座前约束校验不通过

### 6. 规则校验

- 输入：当前排座结果、固定座位映射、特殊约束。
- 输出：`RuleCheckResult`。
- 关键状态变化：不修改排座结果，只生成规则状态和未满足原因。
- 可能失败或异常：
  - 配置本身存在冲突
  - 约束可表达，但在当前布局下无法全部满足

### 7. 手动调整

- 输入：两名已分配座位的学生。
- 输出：交换座位后的 `List<SeatingAssignment>`。
- 关键状态变化：
  - 成功换座后保留上一版结果，支持撤销最近一次换座
  - 换座选择状态在确认或撤销后清空
- 可能失败：
  - 点击空座位
  - 固定座位学生参与换座
  - 换座会破坏当前规则

### 8. 导出结果

- 输入：当前座位结果和教室布局。
- 输出：图片导出结果或 CSV 文件路径。
- 关键状态变化：不修改业务数据。
- 可能失败：
  - 截图失败
  - 相册保存失败
  - CSV 保存取消
  - 临时文件创建失败

## 4. 数据模型说明

核心模型位于 [student_models.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/models/student_models.dart)。

### Student

- `id`：学生唯一标识，当前导入阶段通常按“姓名 + 行号”生成。
- `name`：学生姓名。
- `scores`：`List<SubjectScore>`，包含总分和各科成绩。
- `rank`：可选排名。

关系：

- `Student` 是排座主对象。
- 一个学生在最终结果中最多对应一个 `SeatPosition`。

### SubjectScore

- `subject`：学科名称，例如“语文”“数学”“英语”“总分”。
- `score`：对应分数。

### Seat / SeatPosition

- `row`：0 基行索引。
- `col`：0 基列索引。

关系：

- `SeatPosition` 是所有座位相关逻辑的基础坐标。

### SeatingAssignment

- `seat`：目标座位。
- `student`：坐在该座位的学生。

关系：

- 表示“学生 -> 座位”的最终分配结果。

### ClassroomLayout

- `rows`：教室总行数。
- `cols`：教室总列数。
- `disabledSeats`：不可用座位列表。

关系：

- 决定算法可以使用的全部座位边界。

### Constraint

约束模型位于 [constraint_models.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/algorithm/core/constraint_models.dart)。

- `StudentPairConstraint.studentAId`
- `StudentPairConstraint.studentBId`
- `StudentPairConstraint.type`

`PairConstraintType` 包含：

- `mustAdjacent`
- `cannotAdjacent`
- `mustDeskMate`
- `mustFrontBack`
- `avoidDeskMate`
- `avoidFrontBack`

关系：

- 描述两名学生之间的相对位置要求。

### SeatGroup

位于 [arrange_models.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/algorithm/core/arrange_models.dart)。

- `groupId`：分组 id
- `seats`：组内座位列表

关系：

- 用于控制分组排座和组间均衡。

### ArrangementResult / ArrangeResult

位于 [arrange_models.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/algorithm/core/arrange_models.dart)。

- `assignments`：最终分配
- `groups`：本次使用的座位分组
- `deskMatePairs`：最终同桌对
- `studentToSeat`：学生 id 到座位的派生映射

## 5. 排座算法说明

核心入口位于 [seat_arranger.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/algorithm/seat_arranger.dart)。

### 输入

- 学生列表：`List<Student>`
- 教室布局：`ClassroomLayout`
- 固定座位：`Map<String, String>`，key 为 `row-col`
- 约束规则：`List<StudentPairConstraint>`
- 分组策略：`GroupingModeType`
- 搭配策略：`PairingStrategyType`
- 名次差阈值：`rankGapThreshold`

### 核心流程

#### 1. 数据预处理

- 建立学生索引
- 过滤无效固定座位
- 构建可用座位列表
- 为未固定学生构建 `StudentProfile`
- 统一通过 `studentTotalScore` 计算总分排序口径

#### 2. 分组

- `NoGroupingMode`：所有可用座位视为一个组
- `UserDefinedGroupingMode`：按用户自定义座位组排座；未覆盖的座位进入兜底组

#### 3. 搭配（pairing）

- `LeaderHelperStrategy`：倾向“强带弱”
- `SubjectComplementStrategy`：倾向“优势学科互补”
- 同时受名次差阈值约束影响

#### 4. 分配座位

- 固定座位先落位
- 非固定学生按配对结果填入同桌位
- 剩余学生按剩余座位补位

#### 5. 应用约束优化

优化器位于 [constraint_optimizer.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/algorithm/constraints/constraint_optimizer.dart)。

- 固定座位整理
- 组间均衡优化
- 同桌名次差优化
- 特殊规则局部交换优化

#### 6. 生成结果

- 输出最终 `assignments`
- 生成同桌对
- 生成学生到座位映射

### 输出

- 学生 -> 座位映射：`List<SeatingAssignment>`
- 规则诊断信息：`RuleCheckResult`

### 当前算法特点

- 启发式
- 规则驱动
- 局部交换优化
- 强调可解释性，不追求严格全局最优

## 6. 约束规则体系

### 固定座位

- 含义：指定某个学生必须坐在某个座位。
- 作用阶段：排座前、排座中、排座后。
- 是否可能冲突：是，例如固定在不可用座位、与必须同桌规则冲突。

### 必须相邻

- 含义：两名学生必须是同桌或前后排。
- 作用阶段：排座后优化、排座后诊断。
- 是否可能冲突：是。

### 不能相邻

- 含义：两名学生不能同桌，也不能前后排。
- 作用阶段：排座后优化、排座后诊断。
- 是否可能冲突：是。

### 必须同桌

- 含义：两名学生必须在同一行相邻列。
- 作用阶段：排座后优化、排座后诊断。
- 是否可能冲突：是。

### 必须前后排

- 含义：两名学生必须在同一列相邻行。
- 作用阶段：排座后优化、排座后诊断。
- 是否可能冲突：是。

### 避免同桌

- 含义：两名学生不能成为同桌。
- 作用阶段：排座后优化、排座后诊断。
- 是否可能冲突：是。

### 避免前后排

- 含义：两名学生不能成为前后排。
- 作用阶段：排座后优化、排座后诊断。
- 是否可能冲突：是。

### 名次差阈值

- 含义：尽量控制同桌两人的名次差不超过阈值。
- 作用阶段：搭配阶段、排座后优化阶段。
- 是否可能冲突：是，常与固定座位和特殊关系约束竞争。

### 分组策略

- 优生带帮扶：更倾向强弱搭配。
- 学科优势互补：更倾向学科互补。
- 自定义分组：让座位按老师指定区域进行排座。

作用阶段：

- 排座前配置
- 排座中分组、搭配和组间均衡

是否可能冲突：

- 是，例如自定义分组边界过窄，会降低特殊规则满足率。

## 7. Excel 导入规则

导入逻辑位于 [excel_import_service.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/services/excel_import_service.dart)。

### 支持字段

- 姓名
- 排名
- 总分
- 各科成绩

### 自动识别逻辑

- 通过表头关键字识别姓名列、排名列、总分列
- 其余可解析数值的成绩列作为学科成绩
- 默认读取第一个工作表

### 排序优先级

导入补排名时的优先级如下：

1. 总分
2. 各科总和
3. 原始排名

### 异常处理

- 缺少姓名列：抛出 `ExcelImportException`
- 无工作表：抛出异常
- 数据不足：抛出异常
- 空姓名行：跳过
- 非数字成绩：忽略该单元格
- 无有效学生：抛出异常

## 8. 规则诊断机制

### 什么时候检测

- 自动排座完成后
- 手动换座前
- 导出前

### 如何提示用户

- 自动排座后：通过弹窗提示部分未满足规则
- 手动换座：若换座会破坏规则，则直接拦截
- 导出前：弹出提醒，列出风险项

### 阻塞性错误 vs 警告

阻塞性错误：

- 学生为空
- 布局未配置
- 当前处于编辑模式
- 可用座位不足
- 排座前约束校验失败

警告：

- 仍有未安排学生
- 排座结果存在未满足规则
- 当前仍处于编辑状态但用户仍想导出

## 9. 手动换座逻辑

### 换座流程

1. 进入手动换座模式
2. 选择第一名学生
3. 选择第二名学生
4. 检查是否涉及固定座位
5. 模拟交换并重新做规则校验
6. 校验通过后应用交换

### 如何校验规则

- 调用 `SeatArranger.checkRules`
- 若交换后违反当前规则，则拒绝交换

### 是否允许破坏规则

- 默认不允许

### 是否支持撤销

- 支持撤销最近一次换座
- 不支持多步撤销栈

## 10. 项目结构说明

### `models`

- [student_models.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/models/student_models.dart)
- 职责：定义学生、座位、排座结果基础模型

### `services`

- [excel_import_service.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/services/excel_import_service.dart)
- [seat_export_service.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/services/seat_export_service.dart)
- 职责：处理 Excel 导入、图片导出、CSV 导出

### `algorithm`

- [seat_arranger.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/algorithm/seat_arranger.dart)
- [constraint_optimizer.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/algorithm/constraints/constraint_optimizer.dart)
- [student_score_utils.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/algorithm/core/student_score_utils.dart)
- [seat_utils.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/algorithm/core/seat_utils.dart)
- `grouping/`：座位分组模式
- `pairing/`：学生搭配策略
- `core/`：算法公共模型与工具

职责：

- `core`：共享模型和工具函数
- `grouping`：决定座位如何分组
- `pairing`：决定学生如何配对
- `constraints`：负责排座后的局部优化
- `seat_arranger.dart`：总调度入口

### `screens`

- [home_page.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/screens/home_page.dart)
- 职责：页面状态管理、业务编排、弹窗调度、结果展示

### `widgets`

- `screens/widgets/` 下各弹窗和展示组件
- 职责：拆分首页 UI，降低单文件视图复杂度

### `test`

- [seat_arranger_test.dart](/e:/Programs/pythonCode/Android/seat_planner/test/seat_arranger_test.dart)
- [excel_import_service_test.dart](/e:/Programs/pythonCode/Android/seat_planner/test/excel_import_service_test.dart)
- [seat_export_service_test.dart](/e:/Programs/pythonCode/Android/seat_planner/test/seat_export_service_test.dart)
- [widget_test.dart](/e:/Programs/pythonCode/Android/seat_planner/test/widget_test.dart)

职责：

- 算法正确性
- 导入逻辑
- 导出逻辑
- 基础 widget 渲染

## 11. 已有测试说明

### 当前测试

- `seat_arranger_test.dart`
  - 固定座位
  - 特殊约束
  - 总分计算口径
  - 排座前校验
  - 同桌名次差
- `excel_import_service_test.dart`
  - 总分导入
  - 学科求和补排名
  - 显式排名解析
  - 缺少姓名列异常
- `seat_export_service_test.dart`
  - CSV 生成
  - 不可用座位留空
  - CSV 转义
- `widget_test.dart`
  - 应用基本渲染

### 当前覆盖范围

- 核心算法有一定覆盖
- Excel 导入已有关键路径覆盖
- CSV 导出已有纯逻辑覆盖

### 测试不足

- 首页复杂交互覆盖仍然有限
- 图片导出依赖平台能力，自动化覆盖不足
- 复杂约束组合场景仍可继续补测试

## 12. 已知限制 / 待优化点

### 业务层面

- `home_page.dart` 仍承担较多业务编排职责
- 固定座位当前仍以 `Map<String, String>` 形式参与首页状态管理
- 自定义分组、固定座位、特殊约束之间的组合仍然复杂

### 算法层面

- 当前算法是启发式，不保证全局最优
- 复杂规则冲突时，只能尽量满足并给出诊断
- 学科互补策略主要围绕常见主科，扩展性有限

### 测试层面

- Widget 交互测试不足
- 多步手动换座和复杂导出提示尚缺专门测试
- 复杂约束冲突组合的用例仍可增加

### 结构层面

- 首页仍有进一步拆分空间
- 部分状态切换逻辑存在继续抽象的空间
- 固定座位强类型模型已经准备好，但页面层还未完全接入

## 开发说明

### 常用命令

```bash
flutter pub get
dart analyze
flutter test
flutter run
```

### 建议修改顺序

1. 先补测试，再动排座规则
2. 优先抽提状态 helper，再考虑更大重构
3. 涉及算法行为变化时，必须同步补 `seat_arranger_test.dart`

### 代码阅读入口

推荐从下面几处开始：

1. [home_page.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/screens/home_page.dart)
2. [seat_arranger.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/algorithm/seat_arranger.dart)
3. [constraint_optimizer.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/algorithm/constraints/constraint_optimizer.dart)
4. [excel_import_service.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/services/excel_import_service.dart)
5. [student_models.dart](/e:/Programs/pythonCode/Android/seat_planner/lib/models/student_models.dart)

