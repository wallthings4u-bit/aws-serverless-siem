import json
import os
import urllib.parse
from datetime import datetime, timezone
import boto3
import pandas as pd

# AWSサービスを操作するための窓口（クライアント）を準備
s3_client = boto3.client("s3")
sns_client = boto3.client("sns")

# 保存先のデータレイク倉庫名と、通報先のSNS（メール）宛先は環境変数から受け取る
# ※入力元の生ログ倉庫（raw_logs）は、S3から届く通知伝票（event）の中に自動で書かれているためここには不要
DATALAKE_BUCKET = os.environ["DATALAKE_BUCKET"]
SNS_TOPIC_ARN = os.environ["SNS_TOPIC_ARN"]
ENVIRONMENT = os.environ.get("ENVIRONMENT", "dev")


# 【仕事①：取得】S3の通知伝票に書かれた場所から、JSONLファイルの中身を取ってくる
def load_logs_from_s3(bucket: str, key: str) -> list[dict]:
    # S3からファイルを取得し、UTF-8文字列として読み込む
    response = s3_client.get_object(Bucket=bucket, Key=key)
    content = response["Body"].read().decode("utf-8").strip()
    if not content:
        return []

    # JSON Lines形式（1行に1つのJSONが並んでいる形式）を1行ずつ読み込んでリストにする
    records = []
    for line in content.splitlines():
        line = line.strip()
        if line:
            records.append(json.loads(line))
    return records


# 【仕事②：検品】ログの中身をチェックして、怪しい動き（脅威）がないか探す
def detect_threats(df: pd.DataFrame) -> list[dict]:
    alerts = []
    if df.empty:
        return alerts

    # パターンA：ブルートフォース攻撃（同一IPアドレスから認証失敗 status_code=401 が5回以上）
    if "event_name" in df.columns and "source_ip" in df.columns and "status_code" in df.columns:
        # ログイン操作（ConsoleLogin）のうち、ステータスコードが401（認証失敗）の行だけを抽出
        failed_logins = df[
            (df["event_name"] == "ConsoleLogin")
            & (df["status_code"] == 401)
        ]
        # IPアドレスごとに失敗回数を集計し、5回以上なら警告リストに追加
        ip_counts = failed_logins["source_ip"].value_counts()
        for ip, count in ip_counts.items():
            if count >= 5:
                alerts.append(
                    {
                        "threat_type": "BruteForceAttack",
                        "severity": "HIGH",
                        "source_ip": ip,
                        "count": int(count),
                        "detail": f"同一IP ({ip}) から {count} 回の認証失敗（401）を検知しました。",
                    }
                )

    # パターンB：海外IPからの高リスク特権API操作検知（日本 JP 以外からの特権操作）
    high_risk_actions = {
        "AttachUserPolicy",
        "DeleteBucket",
        "CreateAccessKey",
        "CreateUser",
        "PutUserPolicy",
    }
    if "country" in df.columns and "event_name" in df.columns:
        # 国コードが JP（日本）以外、かつ監視対象の高リスクAPIに当てはまる行を抽出
        foreign_priv = df[
            (df["country"] != "JP")
            & (df["event_name"].isin(high_risk_actions))
        ]
        for _, row in foreign_priv.iterrows():
            alerts.append(
                {
                    "threat_type": "ForeignPrivilegedAPI",
                    "severity": "CRITICAL",
                    "source_ip": row.get("source_ip", "unknown"),
                    "country": row.get("country", "unknown"),
                    "user_name": row.get("user_name", "unknown"),
                    "event_name": row.get("event_name", "unknown"),
                    "detail": (
                        f"海外IP ({row.get('source_ip')} / {row.get('country')}) から "
                        f"ユーザー「{row.get('user_name')}」が高リスクAPI ({row.get('event_name')}) を実行しました。"
                    ),
                }
            )

    return alerts


# 【仕事③：通報】怪しい動きが見つかった場合、SNS経由で管理者に警告メールを送る
def send_sns_alert(alerts: list[dict], source_key: str) -> None:
    subject = f"[{ENVIRONMENT.upper()}] AWS SIEM 脅威検知アラート ({len(alerts)}件)"
    lines = [
        f"環境: {ENVIRONMENT}",
        f"対象ログ: {source_key}",
        f"検知件数: {len(alerts)} 件",
        "-" * 40,
    ]
    # 見つかった脅威を1件ずつメール本文に書き出す
    for alert in alerts:
        lines.append(f"[{alert['severity']}] {alert['threat_type']}: {alert['detail']}")

    # メール件名（100文字制限）と本文を指定してSNSへ送信
    sns_client.publish(
        TopicArn=SNS_TOPIC_ARN,
        Subject=subject[:100],
        Message="\n".join(lines),
    )


# 【仕事④：保管】チェック済みのログを、後でAthenaで分析しやすい形（Parquet）に整えてデータレイク倉庫へしまう
def save_to_datalake(df: pd.DataFrame, alerts: list[dict]) -> str:
    now = datetime.now(timezone.utc)
    df = df.copy()
    # 「いつ分析したか」「脅威があったか」の判定結果列をデータに追加
    df["analyzed_at"] = now.isoformat()
    df["threat_detected"] = len(alerts) > 0

    # Lambda内で唯一ファイルを書き込める一時フォルダ（/tmp）にParquetファイルを作成
    local_path = "/tmp/processed_logs.parquet"
    df.to_parquet(local_path, index=False, engine="pyarrow")

    # 年・月・日のフォルダ分け（パーティション）をしたパスを作ってデータレイク倉庫へアップロード
    s3_key = (
        f"logs/year={now.strftime('%Y')}/month={now.strftime('%m')}/"
        f"day={now.strftime('%d')}/logs_{now.strftime('%Y%m%dT%H%M%SZ')}.parquet"
    )
    s3_client.upload_file(local_path, DATALAKE_BUCKET, s3_key)
    return s3_key


# 【全体の司令塔】raw_logsバケットにファイルが置かれた瞬間、AWSから通知伝票（event）を受け取って動き出すメイン関数
def lambda_handler(event: dict, context) -> dict:
    processed_files = 0
    total_alerts = 0

    # AWSから届いた通知伝票（event）の中身を1件ずつ確認する
    for record in event.get("Records", []):
        # 伝票に書かれた「どのバケット（raw_logs）の」「どのファイルか」を読み取る
        bucket = record["s3"]["bucket"]["name"]
        key = urllib.parse.unquote_plus(record["s3"]["object"]["key"])

        # ① 伝票の場所からログの中身を取ってくる
        logs = load_logs_from_s3(bucket, key)
        if not logs:
            continue

        # ② 取ってきたログを表形式（DataFrame）にして、怪しい動きがないか探す
        df = pd.DataFrame(logs)
        alerts = detect_threats(df)

        # ③ 怪しい動きが見つかったときだけ、メールで通報する
        if alerts:
            send_sns_alert(alerts, key)
            total_alerts += len(alerts)

        # ④ 最後に、分析しやすい形（Parquet）に直してデータレイク倉庫へしまう
        save_to_datalake(df, alerts)
        processed_files += 1

    return {
        "statusCode": 200,
        "body": json.dumps(
            {
                "processed_files": processed_files,
                "total_alerts": total_alerts,
            },
            ensure_ascii=False,
        ),
    }
