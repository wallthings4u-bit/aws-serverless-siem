# AWS公式のLambda用Python 3.12ベースイメージを使用
FROM public.ecr.aws/lambda/python:3.12

# 依存ライブラリ一覧をコンテナ内にコピーしてインストール
COPY requirements.txt ${LAMBDA_TASK_ROOT}/
RUN pip install --no-cache-dir -r ${LAMBDA_TASK_ROOT}/requirements.txt

# アプリケーションコードをコンテナ内にコピー
COPY handler.py ${LAMBDA_TASK_ROOT}/

# Lambda起動時に実行する関数を指定（ファイル名.関数名）
CMD ["handler.lambda_handler"]
