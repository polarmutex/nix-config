{
  flake.nixosModules.ollama-service = {self', ...}: {
    services.ollama = {
      enable = true;
      package = self'.packages.ollama-cuda;
      environmentVariables = {
        OLLAMA_ORIGINS = "moz-extension://*,chrome-extension://*,safari-web-extension://*";
        OLLAMA_CONTEXT_LENGTH = "64000";
        # Shrink the 64k KV cache so 14-20B models stay in 16 GB of VRAM.
        OLLAMA_FLASH_ATTENTION = "1";
        OLLAMA_KV_CACHE_TYPE = "q8_0";
      };
      # Optional: preload models, see https://ollama.com/library
      loadModels = [
        "qwen3:14b"
        "qwen2.5-coder:14b"
        "gemma3:12b"
        "gpt-oss:20b"
        "ministral-3:14b"
      ];
    };
  };
}
