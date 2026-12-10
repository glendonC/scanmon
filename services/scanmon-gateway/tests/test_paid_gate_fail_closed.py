"""The measuring and seeding clients never reach a billed server by accident: a server is taken
as billed unless it says otherwise, and a server on another machine needs a flag of its own."""

from __future__ import annotations

import httpx
import pytest

from scanmon_gateway.api.app import create_app
from scanmon_gateway.providers.base import MODEL_URL_ENV
from scripts import measure_new_species as measure
from scripts import seed_species as seed
from tests.test_measure_new_species import BILLED_HEALTH
from tests.test_seed_species import write_photos
from tests.test_species_design_timing import BASE_URL, make_settings, new_species_app


@pytest.mark.parametrize(
    "health",
    [
        # An older or foreign server that says nothing about billing.
        {k: v for k, v in BILLED_HEALTH.items() if k not in {"model_calls_billed", "is_mock"}},
        {**BILLED_HEALTH, "model_calls_billed": None},
        {k: v for k, v in BILLED_HEALTH.items() if k != "model_calls_billed"} | {"is_mock": True},
        {},
    ],
)
def test_a_server_that_does_not_say_it_is_free_is_taken_as_billed(health) -> None:
    ok, plan = measure.paid_gate(health, calls=2, usd_each=0.127, paid=False, what="scans")
    assert ok is False
    assert "--paid" in plan


def test_only_a_plain_no_from_the_server_opens_the_gate() -> None:
    free = {**BILLED_HEALTH, "model_calls_billed": False}
    ok, plan = measure.paid_gate(free, calls=2, usd_each=0.127, paid=False, what="scans")
    assert ok is True and "not billed" in plan


@pytest.mark.asyncio
async def test_a_real_provider_reports_billed_whatever_url_its_calls_go_to(
    tmp_path, monkeypatch
) -> None:
    # A stand-in, a proxy, or the real URL written with a trailing slash: the server cannot
    # know which, so it says billed whenever a real provider with a key is set up.
    for url in ("http://127.0.0.1:9911/v1/messages", "https://api.anthropic.com/v1/messages/"):
        monkeypatch.setenv(MODEL_URL_ENV, url)
        app = new_species_app(tmp_path / url.rsplit(":", 1)[-1].replace("/", "_"))
        transport = httpx.ASGITransport(app=app)
        async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
            health = (await client.get("/health")).json()
        assert health["model_calls_billed"] is True, url

    monkeypatch.delenv(MODEL_URL_ENV)
    plain = create_app(settings=make_settings(tmp_path / "plain"))
    transport = httpx.ASGITransport(app=plain)
    async with httpx.AsyncClient(transport=transport, base_url=BASE_URL) as client:
        assert (await client.get("/health")).json()["model_calls_billed"] is False


@pytest.mark.parametrize(
    ("url", "local"),
    [
        ("http://127.0.0.1:8792", True),
        ("http://localhost:8080", True),
        ("http://[::1]:8080", True),
        ("http://127.8.9.10", True),
        ("http://192.168.1.20:8080", False),
        ("https://scanmon.example.com", False),
        ("http://127.0.0.1.example.com:8080", False),
        ("http://localhost.example.com", False),
        ("not a url", False),
    ],
)
def test_which_servers_count_as_this_machine(url, local) -> None:
    assert measure.is_local_url(url) is local


def _refuse_any_connection(monkeypatch, module) -> list[dict]:
    opened: list[dict] = []

    def fake_client(**kwargs):
        opened.append(kwargs)
        raise AssertionError("no connection may be opened to a server on another machine")

    monkeypatch.setattr(module.httpx, "AsyncClient", fake_client)
    return opened


@pytest.mark.asyncio
async def test_the_measuring_client_refuses_a_server_on_another_machine(
    monkeypatch, capsys
) -> None:
    opened = _refuse_any_connection(monkeypatch, measure)
    code = await measure.main_async(
        ["--url", "http://192.168.1.20:8080", "--drawn", "1", "--token", "lan-token", "--paid"]
    )
    assert code == measure.EXIT_CANNOT_RUN
    assert opened == []
    assert "--allow-remote" in capsys.readouterr().out


@pytest.mark.asyncio
async def test_the_seeding_client_refuses_a_server_on_another_machine(
    tmp_path, monkeypatch, capsys
) -> None:
    write_photos(tmp_path, ["phone.jpg"])
    opened = _refuse_any_connection(monkeypatch, seed)
    code = await seed.main_async(
        ["--photos", str(tmp_path), "--url", "https://scanmon.example.com", "--paid"]
    )
    assert code == measure.EXIT_CANNOT_RUN
    assert opened == []
    assert "--allow-remote" in capsys.readouterr().out


@pytest.mark.asyncio
async def test_allow_remote_lets_both_clients_reach_another_machine(
    tmp_path, monkeypatch, capsys
) -> None:
    asked: list[str] = []

    def handler(request: httpx.Request) -> httpx.Response:
        asked.append(str(request.url))
        return httpx.Response(200, json=BILLED_HEALTH)

    real_client = httpx.AsyncClient

    def fake_client(**kwargs):
        return real_client(transport=httpx.MockTransport(handler), base_url=kwargs["base_url"])

    monkeypatch.setattr(measure.httpx, "AsyncClient", fake_client)
    monkeypatch.setattr(seed.httpx, "AsyncClient", fake_client)
    remote = "http://192.168.1.20:8080"
    code = await measure.main_async(["--url", remote, "--allow-remote", "--drawn", "1"])
    assert code == measure.EXIT_NEEDS_PAID
    write_photos(tmp_path, ["phone.jpg"])
    code = await seed.main_async(["--photos", str(tmp_path), "--url", remote, "--allow-remote"])
    assert code == measure.EXIT_NEEDS_PAID
    assert asked == [f"{remote}/health", f"{remote}/health"]


# ---------------------------------------------------------------------------
# A proxy named in the environment is not used: the token and photos go to --url only
# ---------------------------------------------------------------------------

import asyncio  # noqa: E402


async def _listening_proxy(got: list[str]):
    """A local server that would act as an HTTP proxy, recording every request line."""

    async def handle(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        try:
            head = await reader.readuntil(b"\r\n\r\n")
        except asyncio.IncompleteReadError:
            return
        got.append(head.decode("latin1").split("\r\n")[0])
        body = b'{"model_calls_billed": false, "species_design": {"enabled": true}}'
        writer.write(
            b"HTTP/1.1 200 OK\r\ncontent-type: application/json\r\ncontent-length: "
            + str(len(body)).encode()
            + b"\r\n\r\n"
            + body
        )
        await writer.drain()
        writer.close()

    return await asyncio.start_server(handle, "127.0.0.1", 0)


@pytest.mark.asyncio
@pytest.mark.parametrize("tool", ["measure", "seed"])
async def test_a_proxy_from_the_environment_never_sees_the_token_or_a_photo(
    tool, tmp_path, monkeypatch
) -> None:
    got: list[str] = []
    proxy = await _listening_proxy(got)
    port = proxy.sockets[0].getsockname()[1]
    for name in ("HTTP_PROXY", "http_proxy", "ALL_PROXY", "all_proxy"):
        monkeypatch.setenv(name, f"http://127.0.0.1:{port}")
    monkeypatch.delenv("NO_PROXY", raising=False)
    monkeypatch.delenv("no_proxy", raising=False)
    # Nothing listens on port 9 of this machine: only a proxy could answer for it.
    dead = "http://127.0.0.1:9"
    try:
        if tool == "measure":
            call = measure.main_async(["--url", dead, "--drawn", "1", "--token", "room-token"])
        else:
            write_photos(tmp_path, ["phone.jpg"])
            call = seed.main_async(["--photos", str(tmp_path), "--url", dead, "--token", "room-token"])
        code = await call
    finally:
        proxy.close()
        await proxy.wait_closed()
    # Before: the proxy got /health, said "not billed", then got the photo and the token.
    assert got == []
    assert code == measure.EXIT_CANNOT_RUN
