import json
import os
import random
from datetime import datetime, timedelta, timezone
import boto3

s3_client = boto3.client("s3")
RAW_BUCKET_NAME = os.environ["RAW_BUCKET_NAME"]


# 日本国内IPからの正常なアクセスログを生成する
def generate_normal_logs(base_time: datetime, count: int = 20) -> list[dict]:
    normal_users = ["alice", "bob", "charlie", "tanaka", "suzuki"]
    normal_ips = ["203.0.113.10", "203.0.113.11", "198.51.100.25", "198.51.100.30"]
    normal_actions = ["ConsoleLogin", "GetObject", "ListBuckets", "DescribeInstances"]

    logs = []
    for i in range(count):
        event_time = base_time - timedelta(seconds=random.randint(10, 3000))
        logs.append(
            {
                "event_time": event_time.isoformat(),
                "source_ip": random.choice(normal_ips),
                "country": "JP",
                "user_name": random.choice(normal_users),
                "event_name": random.choice(normal_actions),
                "status_code": 200,
                "user_agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64)",
            }
        )
    return logs


# シナリオ1: 同一IPからの短時間401連続発生後の200（ブルートフォース突破）を生成
def generate_bruteforce_attack(base_time: datetime) -> list[dict]:
    attacker_ip = "45.33.32.156"
    target_user = "admin-user"
    logs = []

    # 5回の認証失敗（401）を数秒間隔で発生させる
    for i in range(5):
        event_time = base_time - timedelta(seconds=(60 - i * 5))
        logs.append(
            {
                "event_time": event_time.isoformat(),
                "source_ip": attacker_ip,
                "country": "JP",
                "user_name": target_user,
                "event_name": "ConsoleLogin",
                "status_code": 401,
                "user_agent": "python-requests/2.31.0",
            }
        )

    # 6回目に認証成功（200）で突破
    success_time = base_time - timedelta(seconds=30)
    logs.append(
        {
            "event_time": success_time.isoformat(),
            "source_ip": attacker_ip,
            "country": "JP",
            "user_name": target_user,
            "event_name": "ConsoleLogin",
            "status_code": 200,
            "user_agent": "python-requests/2.31.0",
        }
    )
    return logs


# シナリオ2: 海外IPからの高リスク特権API実行を生成
def generate_foreign_privileged_action(base_time: datetime) -> list[dict]:
    foreign_sources = [
        {"ip": "185.220.101.42", "country": "DE"},
        {"ip": "91.240.118.172", "country": "RU"},
        {"ip": "104.244.72.115", "country": "US"},
    ]
    high_risk_actions = ["AttachUserPolicy", "DeleteBucket", "CreateAccessKey"]

    attacker = random.choice(foreign_sources)
    event_time = base_time - timedelta(seconds=15)

    return [
        {
            "event_time": event_time.isoformat(),
            "source_ip": attacker["ip"],
            "country": attacker["country"],
            "user_name": "compromised-service-account",
            "event_name": random.choice(high_risk_actions),
            "status_code": 200,
            "user_agent": "aws-cli/2.15.0 Python/3.12.0",
        }
    ]


# Lambdaエントリーポイント：正常ログと攻撃ログを統合してS3へJSONL出力する
def lambda_handler(event, context):
    now = datetime.now(timezone.utc)

    # 正常ログ + 2種類の攻撃シナリオを統合してシャッフル
    all_logs = []
    all_logs.extend(generate_normal_logs(now, count=20))
    all_logs.extend(generate_bruteforce_attack(now))
    all_logs.extend(generate_foreign_privileged_action(now))
    random.shuffle(all_logs)

    # JSON Lines形式（1行1JSON）に変換
    jsonl_body = "\n".join(json.dumps(record, ensure_ascii=False) for record in all_logs)

    # パーティションを意識したS3キー（raw/YYYY/MM/DD/HHMMSS.jsonl）で出力
    s3_key = f"raw/{now.strftime('%Y/%m/%d/%H%M%S')}.jsonl"

    s3_client.put_object(
        Bucket=RAW_BUCKET_NAME,
        Key=s3_key,
        Body=jsonl_body.encode("utf-8"),
        ContentType="application/x-ndjson",
    )

    return {
        "statusCode": 200,
        "body": json.dumps(
            {
                "message": "Security logs generated successfully",
                "bucket": RAW_BUCKET_NAME,
                "key": s3_key,
                "record_count": len(all_logs),
            }
        ),
    }
