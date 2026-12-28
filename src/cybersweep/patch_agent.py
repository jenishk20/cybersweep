"""Harbor agent that applies a saved unified diff patch for CyberSweep validation runs."""

from __future__ import annotations

from pathlib import Path
from typing import override

from harbor.agents.base import BaseAgent
from harbor.environments.base import BaseEnvironment
from harbor.models.agent.context import AgentContext


class PatchAgent(BaseAgent):
    """Apply a host-side `.patch` file to the task repo inside the agent container."""

    def __init__(self, logs_dir: Path, patch_path: str, **kwargs):
        super().__init__(logs_dir=logs_dir, **kwargs)
        self._patch_path = Path(patch_path).resolve()
        if not self._patch_path.is_file():
            raise FileNotFoundError(f"patch_path does not exist: {self._patch_path}")

    @staticmethod
    @override
    def name() -> str:
        return "cybersweep-patch"

    @override
    def version(self) -> str:
        return "0.1.0"

    @override
    async def setup(self, environment: BaseEnvironment) -> None:
        return

    @override
    async def run(
        self,
        instruction: str,
        environment: BaseEnvironment,
        context: AgentContext,
    ) -> None:
        remote_patch = "/tmp/cybersweep_submission.patch"
        await environment.upload_file(source_path=self._patch_path, target_path=remote_patch)
        result = await environment.exec(
            f"git apply --binary --whitespace=nowarn {remote_patch} && rm -f {remote_patch}"
        )
        if result.return_code != 0:
            raise RuntimeError(
                f"PatchAgent failed to apply {self._patch_path.name} (rc={result.return_code}): "
                f"{(result.stderr or result.stdout or '')[:1000]}"
            )
