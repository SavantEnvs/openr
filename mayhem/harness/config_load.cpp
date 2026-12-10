// Fuzzes openr's configuration loading: openr::Config(const std::string& configFile) reads the file,
// SimpleJSON-deserializes it into thrift::OpenrConfig and validates it (populateInternalDb: areas and
// their RE2 regex sets, KvStore/Spark/segment-routing/policy checks). The input is the config file
// content, written to a scratch file under $TMPDIR as the daemon reads it from disk.
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <exception>
#include <string>
#include <unistd.h>

#include <folly/logging/Init.h>
#include <openr/config/Config.h>

namespace {
std::string gPath;
volatile size_t sink;
} // namespace

extern "C" int LLVMFuzzerInitialize(int*, char***) {
  // Config logs every file read and every rejected config; set once, never changed by an input.
  folly::initLoggingOrDie(".=CRITICAL");
  const char* tmp = std::getenv("TMPDIR");
  std::string tmpl = std::string(tmp && *tmp ? tmp : "/tmp") + "/openr_config_XXXXXX";
  int fd = mkstemp(tmpl.data());
  if (fd < 0) {
    std::perror("mkstemp");
    std::abort();
  }
  close(fd);
  gPath = tmpl;
  return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size) {
  FILE* f = std::fopen(gPath.c_str(), "wb");
  if (!f) {
    std::abort();
  }
  if (size && std::fwrite(data, 1, size, f) != size) {
    std::abort();
  }
  std::fclose(f);
  try {
    openr::Config config(gPath);
    sink += config.getRunningConfig().size();
    sink += config.getNodeName().size();
    sink += config.getAreas().size();
    sink += config.isV4Enabled();
    auto kv = config.toThriftKvStoreConfig();
    sink += *kv.key_ttl_ms();
  } catch (const std::exception&) {
    // Invalid configs are rejected with thrift::ConfigError / std::invalid_argument /
    // std::out_of_range; the daemon refuses to start, which is the intended outcome.
  }
  return 0;
}
