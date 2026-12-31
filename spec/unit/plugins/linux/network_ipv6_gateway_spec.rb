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

# default via inet6 2001:db8:c::1 dev eth0
describe Ohai::System, "Network Plugin with an IPv4 default route via a global IPv6 address" do
  include LinuxNetworkRecording

  %w{centos-7 debian-9 ubuntu-16.04 ubuntu-24.04 almalinux-10 debian-13}.each do |distro|
    it "sets the addresses from the default route's interface on #{distro}" do
      data = node_data_from("v4via6-#{distro}")
      expect(data[:network][:default_interface]).to eq("eth0")
      expect(data[:network][:default_gateway]).to eq("2001:db8:c::1")
      expect(data[:ipaddress]).to eq("203.0.113.31")
      expect(data[:ip6address]).to eq("2001:db8:c::2")
      expect(data[:macaddress]).to eq("52:54:00:AA:00:0C")
    end
  end
end
