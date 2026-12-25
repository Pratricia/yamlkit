# yamlkit（中文说明）

[![check](https://github.com/Pratricia/yamlkit/actions/workflows/check.yml/badge.svg)](https://github.com/Pratricia/yamlkit/actions/workflows/check.yml)

MoonBit 的 YAML 工具链：lint、格式化、路径查询与编辑、深合并、结构化
diff、JSON Schema 校验、MoonBit 类型生成，共 12 个子命令 + 一套库 API。

English README: [README.md](README.md) · 验收对照：[docs/acceptance.md](docs/acceptance.md)

## 为什么做

MoonBit 已经有 8 个 YAML 解析器，但 mooncakes 上没有已发布的 YAML 工具
链：解析器只解决“读得懂”，检查、格式化、改值、合并、比对、校验仍要每个
项目自己写胶水。

yamlkit 不写第 9 个解析器，而是构建在 `moonbitstack/moonyaml` 的 Node 树
（保留注释、锚点、标签）与 `moonbit-community/yaml` 的标记事件流（带行列
号）之上。仓库 README 的 “Ecosystem audit” 一节列出了生态里所有 YAML CLI
（转换器、demo、单领域检查器）以及它们各自覆盖的范围。

## 状态

- 196 个测试（195 个单元/CLI/一致性测试 + 1 个 README doctest），全部通过
- `moon check --deny-warn`、`moon fmt` 干净
- GitHub Actions：Linux / macOS / Windows + native 二进制安装运行
- mooncakes.io：`Pratricia/yamlkit@0.1.24`
- 外部验证：YAML Test Suite 406 用例、PyYAML 随机 120 文档 × 3 配置、`bench/` 与 `scripts/stress.sh` 非小样例压测、30 组 592 项 + 100 组 1348 项 + 100 组 1455 项 + 1000 组 3380 项声明-行为对抗自查（见 `docs/validation.md`）

## 安装

```bash
# 作为库
moon add Pratricia/yamlkit

# 作为命令（需要原生 C 工具链：Windows 用 MSVC，其它平台 gcc/clang）
moon install Pratricia/yamlkit/cmd/yamlkit
yamlkit --help
```

没有 C 工具链时，用 wasm 目标运行：

```bash
moon build --target wasm
moonrun _build/wasm/debug/build/cmd/yamlkit/yamlkit.wasm -- --help
```

## 子命令

| 命令 | 作用 |
|---|---|
| `lint` | 18 条规则 + 严重级别 + 按规则选项的 `yamlkit.yml`（向上自动发现、严格校验，配置错误/未知键/未知规则退出 2）；text/JSON/SARIF/GitHub；`--list-files`；`--fix` 安全修复；`--exclude`/`--ignore` 与配置 `ignore` 过滤；`--no-config` |
| `fmt` | 缩进/布局/引号/键排序，保留注释，幂等；`--layout flow` 对多行标量/嵌套注释安全退回块格式；`--check` / `--diff` / `-l` 只读检查；`--debug-check` 重解析对比语义、语义变化拒绝写入；按目标文件解析配置与 `--exclude` 过滤；非法参数/配置退出 2 |
| `get` / `set` / `unset` | 路径读写：key、`[n]`、引号 key、`*` 通配、`$`；`--document N` 选择多文档；读取路径时解析锚点别名与 YAML 合并键 `<<` |
| `merge` | 深合并；数组可 `--append-arrays` |
| `diff` | 结构化差异，text / JSON；多文档按位置比较；别名与合并键按读取语义展开 |
| `check` | JSON Schema 子集校验（含 `$ref`、布尔 Schema、`allOf`/`anyOf`/`oneOf`、`not`、`if`/`then`/`else`、`dependentRequired`/`dependentSchemas`、`contains`+`minContains`/`maxContains`、`exclusiveMinimum/Maximum`、`multipleOf`、`uniqueItems`、线性时间正则 `pattern`/`patternProperties`、`propertyNames`、`format`：email/uri/date/time/date-time/ipv4/ipv6/hostname/uuid）；校验前解析别名与合并键；支持配置忽略过滤；`--format json` |
| `gen` | 从样例推断 MoonBit struct（带 `@json.ToJson/FromJson`） |
| `info` | 文档数、节点数、映射/序列/标量、最大深度；`--format json` |
| `rules` / `version` | 规则列表 / 版本 |

`lint`、`fmt`、`check`、`info` 接受目录参数，递归处理 `*.yaml` / `*.yml`
（跳过 `.git`、`_build`、`.mooncakes`、`node_modules`）。

## 快速上手

```bash
# 1. 检查
moon run cmd/yamlkit --target wasm -- lint examples/messy.yaml
# → examples/messy.yaml:9:13: [warning] octal-like: plain '0755' ...
#   examples/messy.yaml:20:18: [warning] truthy: plain 'yes' ...

# 2. 安全修复（只修不改变语义的项）
moon run cmd/yamlkit --target wasm -- lint --fix examples/messy.yaml

# 3. 格式化并排序
moon run cmd/yamlkit --target wasm -- fmt --sort examples/unsorted.yaml

# 4. 读取与修改
moon run cmd/yamlkit --target wasm -- get server.tls examples/base.yaml
moon run cmd/yamlkit --target wasm -- set server.port 9090 examples/base.yaml

# 5. 合并与审阅
moon run cmd/yamlkit --target wasm -- merge examples/base.yaml examples/overlay.yaml
moon run cmd/yamlkit --target wasm -- diff examples/base.yaml examples/overlay.yaml

# 6. 多文档：只改第 2 篇，其余保留
moon run cmd/yamlkit --target wasm -- get kind --document 1 examples/stream.yaml

# 7. Schema 校验
moon run cmd/yamlkit --target wasm -- check --schema examples/server.schema.yaml examples/settings.bad.yaml

# 8. 生成 MoonBit 类型
moon run cmd/yamlkit --target wasm -- gen --name Deploy examples/deployment.yaml
```

退出码：`0` 干净/成功，`1` 有发现或差异，`2` 用法或 I/O 错误。

## 验收对照

| 标准 | 证据 |
|---|---|
| MoonBit 为主 | 全部实现为 MoonBit |
| 仓库公开、提交可追踪 | 公开仓库，持续提交，`v0.1.0` … `v0.1.24` |
| 可运行 | README、`examples/`、`scripts/smoke.sh`、`scripts/stress.sh`、196 个测试、三系统 CI |
| 工作有效 | 新项目，非重复/拆分；同类项目对照见英文 README |
| 开源合规 | Apache-2.0；依赖许可证见 [THIRD_PARTY.md](THIRD_PARTY.md) |
| AI 可解释 | README `#proposal` 的 AI disclosure；`docs/design.md` 说明分层、契约与边界 |
| 安全与测试 | [SECURITY.md](SECURITY.md) 威胁模型与资源上限；[docs/testing.md](docs/testing.md) 测试分组；CI 只读权限 + SHA 固定 action |

更细的证据和复现命令见 [docs/acceptance.md](docs/acceptance.md)。

## 文档

- [README.md](README.md) — 英文完整说明与 `#proposal`
- [docs/rules.md](docs/rules.md) — 每条 lint 规则
- [docs/cli.md](docs/cli.md) — 每个子命令与参数
- [docs/design.md](docs/design.md) — 分层、数据流、契约、边界
- [docs/comparison.md](docs/comparison.md) — 与 yamllint / yamlfmt / gofmt / prettier / yq / yaml-language-server 的功能、测试与安全对标
- [docs/testing.md](docs/testing.md) — 测试分组、性质测试与如何新增测试
- [docs/validation.md](docs/validation.md) — 外部 YAML Test Suite / PyYAML 语料与非小样例压测结果
- [SECURITY.md](SECURITY.md) — 威胁模型、资源上限、漏洞报告
- [docs/acceptance.md](docs/acceptance.md) — 验收对照
- [THIRD_PARTY.md](THIRD_PARTY.md) — 依赖许可证与使用方式
- [CHANGELOG.md](CHANGELOG.md) — 版本记录

## 许可证

Apache-2.0。依赖：`moonbitstack/moonyaml`（Apache-2.0）、
`moonbit-community/yaml`（MIT）、`moonbitlang/x`（Apache-2.0）。
