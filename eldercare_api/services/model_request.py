"""One bounded retry for transient failures of read-only model requests."""

import asyncio
import logging

from openai import APIConnectionError, InternalServerError


async def parse_with_retry(client, *, budget, first_timeout, **request):
    # The SDK's own retries are disabled. Never retry validation, authentication,
    # quota or other client errors. Cancellation must reach the underlying call.
    loop = asyncio.get_running_loop()
    deadline = loop.time() + budget
    async with asyncio.timeout(budget):
        try:
            async with asyncio.timeout(first_timeout):
                return await client.responses.parse(**request)
        except (TimeoutError, APIConnectionError, InternalServerError) as exc:
            if deadline - loop.time() < 5:
                raise
            logging.getLogger("uvicorn.error").warning(
                "MODEL_REQUEST_RETRY type=%s schema=%s",
                type(exc).__name__, request["text_format"].__name__,
            )
            await asyncio.sleep(0.5)
            return await client.responses.parse(**request)
