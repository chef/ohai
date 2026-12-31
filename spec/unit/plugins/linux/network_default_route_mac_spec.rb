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

describe Ohai::System, "Linux Network Plugin's MAC address of the default route's interface" do
  include LinuxNetworkRecording

  %w{centos-6 debian-8 ubuntu-24.04 almalinux-10}.each do |distro|
    # default via 10.99.0.1 dev gre1 src 10.99.0.2
    # gre1 has ARP enabled, as for DMVPN, so it has neither a MAC nor the NOARP flag
    context "with a multipoint GRE tunnel on #{distro}" do
      let(:data) { node_data_from("mgre-#{distro}") }

      it "reports the interfaces, the default route and ipaddress" do
        expect(data[:network][:interfaces].keys).to include("lo", "eth0", "gre1")
        expect(data[:network][:default_interface]).to eq("gre1")
        expect(data[:network][:default_gateway]).to eq("10.99.0.1")
        expect(data[:ipaddress]).to eq("10.99.0.2")
      end
    end

    # default src 203.0.113.23
    #   nexthop via 192.0.2.1 dev eth0 nexthop via 198.51.100.1 dev eth1
    # where 203.0.113.23 is labeled eth0:1
    context "with a multipath route from a labeled address on #{distro}" do
      let(:data) { node_data_from("mpath-#{distro}") }

      it "reports the device of the labeled address, not the label" do
        expect(data[:network][:interfaces].keys).to include("eth0", "eth0:1", "eth1")
        expect(data[:network][:default_interface]).to eq("eth0")
        expect(data[:network][:default_gateway]).to eq("192.0.2.1")
        expect(data[:network][:interfaces]["eth0"][:routes]).to include(include("destination" => "default", "src" => "203.0.113.23"))
      end

      it "sets ipaddress and macaddress" do
        expect(data[:ipaddress]).to eq("203.0.113.23")
        expect(data[:macaddress]).to eq("52:54:00:AA:00:09")
      end
    end
  end
end
