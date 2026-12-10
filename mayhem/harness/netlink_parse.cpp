// Fuzzes openr's netlink message decoding (openr/nl): the bytes are a buffer of netlink messages as
// NetlinkProtocolSocket::processMessage receives them from the kernel. Each message is walked with
// NLMSG_OK/NLMSG_NEXT exactly as processMessage does (NetlinkProtocolSocket.cpp), dispatched on
// nlmsg_type to the public static parseMessage of the matching message class, and the parsed object
// is printed with str() (Route::str() resolves the output interface index, cf. upstream 52fb6e462b).
#include <cstdint>
#include <cstring>
#include <exception>
#include <string>
#include <vector>

#include <linux/netlink.h>
#include <linux/rtnetlink.h>

#include <openr/nl/NetlinkAddrMessage.h>
#include <openr/nl/NetlinkLinkMessage.h>
#include <openr/nl/NetlinkNeighborMessage.h>
#include <openr/nl/NetlinkRouteMessage.h>
#include <openr/nl/NetlinkRuleMessage.h>

using namespace openr::fbnl;

namespace {
volatile size_t sink;

template <typename T>
void consume(const T& obj) {
  std::string s = obj.str();
  sink += s.size();
}
} // namespace

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size) {
  // processMessage reads from a kNetlinkSockRecvBuf array; netlink headers are 4-byte aligned.
  std::vector<uint32_t> buf((size + sizeof(uint32_t) - 1) / sizeof(uint32_t) + 1);
  if (size) {
    std::memcpy(buf.data(), data, size);
  }
  auto* nlh = reinterpret_cast<struct nlmsghdr*>(buf.data());
  int len = static_cast<int>(size);
  for (; NLMSG_OK(nlh, len); nlh = NLMSG_NEXT(nlh, len)) {
    try {
      switch (nlh->nlmsg_type) {
      case RTM_NEWROUTE:
      case RTM_DELROUTE: {
        auto route = NetlinkRouteMessage::parseMessage(nlh);
        consume(route);
        for (const auto& nh : route.getNextHops()) {
          consume(nh);
        }
        break;
      }
      case RTM_NEWLINK:
      case RTM_DELLINK:
        consume(NetlinkLinkMessage::parseMessage(nlh));
        break;
      case RTM_NEWADDR:
      case RTM_DELADDR:
        consume(NetlinkAddrMessage::parseMessage(nlh));
        break;
      case RTM_NEWNEIGH:
      case RTM_DELNEIGH:
        consume(NetlinkNeighborMessage::parseMessage(nlh));
        break;
      case RTM_NEWRULE:
      case RTM_DELRULE:
        consume(NetlinkRuleMessage::parseMessage(nlh));
        break;
      default:
        break;
      }
    } catch (const std::exception&) {
      // The parsers report malformed attributes as exceptions (NlException, folly::IPAddress
      // errors); the daemon treats those as a failed message, not a crash.
    }
  }
  return 0;
}
