"""Upload the already published release files to the private Telegram forum."""
import asyncio
import html
import logging
import os
import re
import secrets
import subprocess
import sys
import time
from pathlib import Path
from zipfile import ZipFile

from telethon import TelegramClient, functions, types
from telethon.sessions import StringSession

try:
    import cryptg  # noqa: F401
    HAS_CRYPTG = True
except ImportError:
    HAS_CRYPTG = False

CHUNK_SIZE = 512 * 1024
PARALLEL_WORKERS = 8
LARGE_FILE_THRESHOLD = 10 * 1024 * 1024
MAX_PART_RETRIES = 3


def release_files():
    if "VERIFIED_APK" in os.environ:
        apk = Path(os.environ["VERIFIED_APK"])
    else:
        apk, = Path(os.environ["APK_DIR"]).glob("*.apk")
    archive, = Path(os.environ["SOURCE_DIR"]).glob(
        os.environ.get("SOURCE_PATTERN", "*-Full-Source-PRIVATE.zip")
    )
    if apk.suffix != ".apk":
        raise ValueError("Expected an APK")
    for path in (apk, archive):
        if path.is_symlink() or not path.is_file() or not path.stat().st_size:
            raise ValueError("Invalid release file")
    with ZipFile(archive) as source:
        if not source.filelist or any(item.flag_bits & 1 for item in source.filelist):
            raise ValueError("Expected a plain source ZIP")
    return apk, archive


def version(apk):
    sdk = Path(os.getenv("ANDROID_HOME") or os.getenv("ANDROID_SDK_ROOT")
               or "/usr/local/lib/android/sdk")
    tools = list((sdk / "build-tools").glob("*/aapt2"))
    if os.getenv("BT"):
        tools.append(Path(os.environ["BT"]) / "aapt2")
    tools.append(Path("toolchain/sdk/android-15/aapt2"))
    aapt = next(path for path in tools if os.access(path, os.X_OK))
    badging = subprocess.check_output(
        [str(aapt), "dump", "badging", str(apk)], text=True,
        stderr=subprocess.DEVNULL, timeout=60, env={"PATH": os.environ["PATH"]},
    )
    package = next(line for line in badging.splitlines() if line.startswith("package:"))
    return re.search(r"\bversionName='([^']+)'", package)[1]


async def destination(client, chat_id, topic_id, app):
    # A StringSession has no entity cache. Resolve the private peer via dialogs.
    async for dialog in client.iter_dialogs():
        if dialog.id == chat_id:
            group = dialog.entity
            break
    else:
        raise RuntimeError("Missing archive group")
    if not (group.megagroup and group.forum and not group.username and not group.usernames
            and group.title == "Сейф сборок UMEDJON" and group.admin_rights
            and group.admin_rights.other and not group.creator):
        raise RuntimeError("Unexpected forum")
    members = await client.get_participants(group, limit=3)
    if members.total != 2 or len(members) != 2 or not any(
        isinstance(m.participant, types.ChannelParticipantCreator) for m in members
    ):
        raise RuntimeError("Unexpected membership")
    result = await client(functions.messages.GetForumTopicsByIDRequest(group, [topic_id]))
    topic, = result.topics
    if topic_id <= 1 or topic.id != topic_id or topic.title != app or topic.closed:
        raise RuntimeError("Unexpected archive topic")
    return group


def _pread_exact(fd, length, offset):
    chunks = []
    remaining = length
    pos = offset
    while remaining > 0:
        data = os.pread(fd, remaining, pos)
        if not data:
            raise IOError("Incomplete archive read")
        chunks.append(data)
        pos += len(data)
        remaining -= len(data)
    return chunks[0] if len(chunks) == 1 else b"".join(chunks)


async def upload_big_parallel(client, path, filename, workers=PARALLEL_WORKERS):
    size = path.stat().st_size
    total = (size + CHUNK_SIZE - 1) // CHUNK_SIZE
    file_id = secrets.randbits(63)
    parts = iter(range(total))
    fd = os.open(path, os.O_RDONLY)
    try:
        async def worker():
            for index in parts:
                offset = index * CHUNK_SIZE
                expected = min(CHUNK_SIZE, size - offset)
                data = _pread_exact(fd, expected, offset)
                for attempt in range(MAX_PART_RETRIES):
                    try:
                        ok = await client(
                            functions.upload.SaveBigFilePartRequest(
                                file_id, index, total, data
                            )
                        )
                        if ok:
                            break
                        raise IOError("Unconfirmed archive part")
                    except Exception:
                        if attempt + 1 >= MAX_PART_RETRIES:
                            raise
                        await asyncio.sleep(0.5 * (2 ** attempt))

        await asyncio.gather(*(worker() for _ in range(min(workers, total))))
    finally:
        os.close(fd)
    return types.InputFileBig(file_id, total, filename)


async def upload_and_send(client, chat_id, topic_id, app, path, mime, caption):
    size = path.stat().st_size
    filename = path.name.replace("-full-source.zip", "-Full-Source-PRIVATE.zip")
    started = time.monotonic()
    if size > LARGE_FILE_THRESHOLD:
        try:
            upload = await upload_big_parallel(client, path, filename)
            group = await destination(client, chat_id, topic_id, app)
            message = await client.send_file(
                group, upload, force_document=True, mime_type=mime,
                attributes=[types.DocumentAttributeFilename(filename)],
                caption=caption, parse_mode="html", reply_to=topic_id,
            )
            if not message or not message.document or message.document.size != size:
                raise RuntimeError("File delivery not confirmed")
            elapsed = max(time.monotonic() - started, 0.001)
            mb = size / (1024 * 1024)
            print(
                f"Telegram delivery confirmed for {path.suffix} "
                f"({mb:.1f} MiB in {elapsed:.1f}s, {mb / elapsed:.2f} MiB/s, parallel={PARALLEL_WORKERS}, cryptg={HAS_CRYPTG})",
                flush=True,
            )
            return
        except Exception as error:
            print(
                f"::warning::Parallel upload fallback for {path.suffix} ({type(error).__name__}); retrying standard send_file",
                flush=True,
            )
    started = time.monotonic()
    group = await destination(client, chat_id, topic_id, app)
    message = await client.send_file(
        group, str(path), force_document=True, mime_type=mime,
        attributes=[types.DocumentAttributeFilename(filename)],
        caption=caption, parse_mode="html", reply_to=topic_id,
    )
    if not message or not message.document or message.document.size != size:
        raise RuntimeError("File delivery not confirmed")
    elapsed = max(time.monotonic() - started, 0.001)
    mb = size / (1024 * 1024)
    print(
        f"Telegram delivery confirmed for {path.suffix} "
        f"({mb:.1f} MiB in {elapsed:.1f}s, {mb / elapsed:.2f} MiB/s, standard, cryptg={HAS_CRYPTG})",
        flush=True,
    )


async def main():
    logging.disable(logging.CRITICAL)
    app = os.environ["APP_NAME"]
    chat_id = int(os.environ["TG_ARCHIVE_CHAT_ID"])
    topic_id = int(os.environ["TG_ARCHIVE_TOPIC_ID"])
    apk, archive = release_files()
    label = f"{app} {version(apk)}"
    source_caption = f"{label} — исходный код и ключи"
    run = (f"{os.environ['GITHUB_SERVER_URL']}/{os.environ['GITHUB_REPOSITORY']}"
           f"/actions/runs/{os.getenv('ORIGINAL_RUN') or os.environ['GITHUB_RUN_ID']}")
    print(f"Telegram archive starting (cryptg={HAS_CRYPTG}, workers={PARALLEL_WORKERS})", flush=True)
    client = TelegramClient(
        StringSession(os.environ["TG_ARCHIVE_SESSION"]),
        int(os.environ["TG_ARCHIVE_API_ID"]), os.environ["TG_ARCHIVE_API_HASH"],
        receive_updates=False, connection_retries=2, request_retries=2,
    )
    try:
        await client.connect()
        if not await client.is_user_authorized():
            raise RuntimeError("Archive login expired")
        await destination(client, chat_id, topic_id, app)
        for path, mime, caption in (
            (apk, "application/vnd.android.package-archive",
             f'{html.escape(label)}\n<a href="{html.escape(run)}">Сборка на GitHub</a>'),
            (archive, "application/zip", html.escape(source_caption)),
        ):
            await upload_and_send(client, chat_id, topic_id, app, path, mime, caption)
    finally:
        await client.disconnect()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except Exception as error:
        # Never include RPC payloads, credentials, or session data in public logs.
        print(f"::warning::Telegram archive failed ({type(error).__name__})")
        sys.exit(1)
