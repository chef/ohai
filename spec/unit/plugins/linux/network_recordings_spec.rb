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

describe Ohai::System, "Linux Network Plugin on recorded setups" do
  include LinuxNetworkRecording

  # eth0 and eth1 in bond0, with the VLANs bond0.100 (dual stack, default
  # routes), vlan200 (in bridge br0) and bond0.300 (802.1ad)
  %w{
    centos-6 centos-7 almalinux-8 almalinux-9 almalinux-10
    debian-8 debian-9 debian-10 debian-11 debian-12 debian-13
    ubuntu-16.04 ubuntu-18.04 ubuntu-20.04 ubuntu-22.04 ubuntu-24.04 ubuntu-26.04
  }.each do |distro|
    context "with VLANs on a bond on #{distro}" do
      let(:data) { node_data_from("bond-#{distro}") }
      let(:interfaces) { data[:network][:interfaces] }

      it "reports the default routes and addresses of the VLAN interface" do
        expect(data[:network][:default_interface]).to eq("bond0.100")
        expect(data[:network][:default_gateway]).to eq("192.0.2.1")
        expect(data[:network][:default_inet6_interface]).to eq("bond0.100")
        expect(data[:network][:default_inet6_gateway]).to eq("2001:db8:64::1")
        expect(data[:macaddress]).to eq("52:54:00:AA:00:01")
        expect(data[:ip6address]).to eq("2001:db8:64::10")
      end

      # 192.0.2.9/24 is a secondary address that sorts first
      it "sets ipaddress to the primary address" do
        expect(interfaces["bond0.100"][:addresses].keys).to include("192.0.2.9", "192.0.2.10")
        expect(data[:ipaddress]).to eq("192.0.2.10")
      end

      it "reports the bond, its ports, VLANs and bridge" do
        expect(interfaces.keys).to contain_exactly("lo", "eth0", "eth1", "bond0", "bond0.100", "bond0.300", "vlan200", "br0")
        expect(interfaces["bond0"][:flags]).to include("MASTER")
        expect(interfaces["eth0"][:flags]).to include("SLAVE")
        expect(interfaces["eth1"][:flags]).to include("SLAVE")
        expect(interfaces.values_at("eth0", "eth1", "bond0", "vlan200", "br0").map { |i| i[:state] }.uniq).to eq(["up"])
        expect(interfaces["br0"][:addresses]).to include("198.51.100.10")
        expect(%w{bond0.100 vlan200 bond0.300}.map { |i| interfaces[i][:vlan][:id] }).to eq(%w{100 200 300})
      end

      it "reports counters for every interface" do
        counters = data[:counters][:network][:interfaces]
        expect(counters.keys).to match_array(interfaces.keys)
        expect(counters["bond0"][:rx].keys).to include("bytes", "packets", "errors", "drop")
        expect(counters["bond0"][:tx].keys).to include("bytes", "packets", "errors", "drop", "carrier", "collisions")
      end
    end
  end

  # the output format changed between these
  %w{centos-6 centos-7 debian-8 ubuntu-16.04 ubuntu-20.04 ubuntu-24.04 almalinux-10 debian-13}.each do |distro|
    context "on #{distro}" do
      # redirect-gateway def1 adds 0.0.0.0/1 and 128.0.0.0/1 through tun0
      it "keeps the LAN's default route with an OpenVPN tunnel" do
        data = node_data_from("ovpn-#{distro}")
        tun0 = data[:network][:interfaces]["tun0"]
        expect(tun0[:addresses]["10.8.0.6"]).to include("prefixlen" => "32", "peer" => "10.8.0.1")
        expect(tun0[:addresses]).to include("2001:db8:8::6")
        expect(tun0[:routes].map { |r| r["destination"] }).to include("0.0.0.0/1", "128.0.0.0/1")
        expect(data[:network][:default_interface]).to eq("eth0")
        expect(data[:ipaddress]).to eq("10.0.0.7")
        expect(data[:macaddress]).to eq("52:54:00:AA:00:05")
      end

      it "reports the addresses of a WireGuard tunnel with the default routes" do
        data = node_data_from("wg-#{distro}")
        expect(data[:network]).to include("default_interface" => "wg0", "default_gateway" => "0.0.0.0", "default_inet6_interface" => "wg0", "default_inet6_gateway" => "::")
        expect(data[:ipaddress]).to eq("10.66.0.2")
        expect(data[:ip6address]).to eq("2001:db8:66::2")
      end

      # 203.0.113.30/32, default via 172.31.1.1 dev eth0 onlink, as at some cloud providers
      it "reports a /32 address whose gateway is on-link" do
        data = node_data_from("onlink-#{distro}")
        expect(data[:network]).to include("default_interface" => "eth0", "default_gateway" => "172.31.1.1", "default_inet6_gateway" => "fe80::1")
        expect(data[:ipaddress]).to eq("203.0.113.30")
        expect(data[:ip6address]).to eq("2001:db8:b::1")
        expect(data[:macaddress]).to eq("52:54:00:AA:00:0B")
      end

      it "reports macvlan, VXLAN, VTI and team interfaces" do
        data = node_data_from("virt-#{distro}")
        interfaces = data[:network][:interfaces]
        expect(interfaces.keys).to include("eth0", "mv0", "vx42", "vti1", "team0", "gre2")
        expect(interfaces["vx42"][:addresses]).to include("10.42.0.1")
        expect(interfaces["vx42"]).not_to include(:vlan)
        expect(interfaces["vti1"][:addresses]).to include("10.43.0.1")
        expect(data[:ipaddress]).to eq("192.0.2.50")
      end
    end
  end
end
