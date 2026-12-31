#
# Copyright:: Copyright (c) 2009-2026 Progress Software Corporation and/or its subsidiaries or affiliates. All Rights Reserved.
# Copyright:: Copyright (c) 2026 Tim Smith
# License:: Apache License, Version 2.0
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#

require "spec_helper"
require "spec/support/linux_network_recording"

describe Ohai::System, "Linux Network Plugin's IPv6 addresses" do
  include LinuxNetworkRecording

  %w{centos-7 debian-8 ubuntu-16.04 ubuntu-20.04 ubuntu-24.04 almalinux-10 debian-13}.each do |distro|
    # pppd: inet6 fe80::cdd2:d440:7b80:1be5 peer fe80::3499:d2c7:7cb7:83da/128 scope link
    it "reports the address and peer of a PPP link on #{distro}" do
      ppp0 = node_data_from("ppp-#{distro}")[:network][:interfaces]["ppp0"]
      expect(ppp0[:addresses]["fe80::cdd2:d440:7b80:1be5"]).to eq(
        "family" => "inet6", "prefixlen" => "128", "scope" => "Link", "tags" => [], "peer" => "fe80::3499:d2c7:7cb7:83da"
      )
    end

    # a 6in4 tunnel: inet6 2001:db8:6::2 peer 2001:db8:6::1/64 scope global
    it "sets ip6address to the address of a 6in4 tunnel with the default route on #{distro}" do
      data = node_data_from("six-#{distro}")
      expect(data[:network][:interfaces]["he-ipv6"][:addresses]["2001:db8:6::2"]).to include("prefixlen" => "64", "peer" => "2001:db8:6::1")
      expect(data[:network][:default_inet6_interface]).to eq("he-ipv6")
      expect(data[:ip6address]).to eq("2001:db8:6::2")
      expect(data[:ipaddress]).to eq("192.0.2.20")
    end
  end

  # iproute2 of CentOS 6 doesn't print the peer
  it "reports addresses with a peer on centos-6" do
    expect(node_data_from("ppp-centos-6")[:network][:interfaces]["ppp0"][:addresses]).to include("fe80::cdd2:d440:7b80:1be5")
    expect(node_data_from("six-centos-6")[:ip6address]).to eq("2001:db8:6::2")
  end

  %w{centos-6 centos-7 debian-8 ubuntu-16.04 ubuntu-20.04 ubuntu-24.04 almalinux-10 debian-13}.each do |distro|
    # since Debian 10 (iproute2 4.20): inet6 2001:db8:60::2/64 metric 100 scope global
    it "reports an address with a route metric on #{distro}" do
      data = node_data_from("metric-#{distro}")
      expect(data[:network][:interfaces]["eth0"][:addresses]["2001:db8:60::2"]).to include("prefixlen" => "64", "scope" => "Global")
      expect(data[:ip6address]).to eq("2001:db8:60::2")
      expect(data[:ipaddress]).to eq("192.0.2.60")
    end

    # recent iproute2 (Debian 13, AlmaLinux 9 and 10): inet6 fe80::5054:ff:feaa:10/64 scope link proto kernel_ll
    it "doesn't report an address's protocol as tags on #{distro}" do
      interfaces = node_data_from("metric-#{distro}")[:network][:interfaces]
      expect(interfaces["eth0"][:addresses]["fe80::5054:ff:feaa:10"]["tags"]).to eq([])
      expect(interfaces["lo"][:addresses]["::1"]["tags"]).to eq([])
    end
  end
end
