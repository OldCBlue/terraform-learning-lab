#!/usr/bin/env bash
# =============================================================
# lock-demo.sh — 演示 Terraform S3 Backend 的分布式 State 锁
#
# 原理：
#   apply 开始时，Terraform 向 DynamoDB 写入一条锁记录 (LockID)
#   第二个 apply 尝试写入相同 LockID 时，DynamoDB 条件写失败
#   → Terraform 抛出 "Error acquiring the state lock"
#
# 使用方式：
#   1. 确保已在 network/ 目录完成 terraform init（指向 S3 backend）
#   2. cd bonus-s3/
#   3. bash lock-demo.sh
# =============================================================

set -euo pipefail

NETWORK_DIR="$(cd "$(dirname "$0")/network" && pwd)"

echo ""
echo "============================================================"
echo " Terraform State Lock 并发演示"
echo " 目标目录: $NETWORK_DIR"
echo "============================================================"
echo ""

# ── 检查工作目录是否已初始化 ──────────────────────────────────
if [[ ! -d "$NETWORK_DIR/.terraform" ]]; then
  echo "❌ ERROR: $NETWORK_DIR/.terraform 不存在"
  echo "   请先在 network/ 目录执行："
  echo "   terraform init -backend-config=../backend.hcl"
  exit 1
fi

echo "▶ 启动 Terminal A — terraform apply（持有锁）..."
echo ""

# ── Terminal A：在后台启动 apply，使用较长 lock-timeout ──────
# -input=false -auto-approve 跳过交互确认，方便演示
# -lock-timeout=60s 让 A 持有锁最多 60 秒
(
  cd "$NETWORK_DIR"
  terraform apply \
    -input=false \
    -auto-approve \
    -lock-timeout=60s \
    2>&1 | sed 's/^/[Terminal A] /'
) &
APPLY_A_PID=$!

# 等待 A 开始并写入锁（DynamoDB 写入通常 < 1s）
sleep 2

echo ""
echo "▶ 启动 Terminal B — terraform apply（尝试抢锁，预期失败）..."
echo ""

# ── Terminal B：立刻尝试 apply，锁超时设为 0s → 立刻报错 ─────
(
  cd "$NETWORK_DIR"
  terraform apply \
    -input=false \
    -auto-approve \
    -lock-timeout=0s \
    2>&1 | sed 's/^/[Terminal B] /'
) || true   # 预期失败，不中断脚本

echo ""
echo "============================================================"
echo " ✅ 演示完成"
echo "    Terminal A 的 apply 仍在后台运行 (PID: $APPLY_A_PID)"
echo "    等待 A 完成..."
echo "============================================================"
echo ""

wait $APPLY_A_PID && echo "[Terminal A] apply 成功完成" || echo "[Terminal A] apply 异常退出"

echo ""
echo "── DynamoDB 锁记录（apply 结束后应已自动释放）────────────"
echo "   若 A 中途崩溃导致锁未释放，执行："
echo "   terraform force-unlock <LOCK_ID>"
echo "   LOCK_ID 在 'Error acquiring the state lock' 输出中可见"
echo ""
