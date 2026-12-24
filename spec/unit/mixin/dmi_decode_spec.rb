#
# Author:: Tim Smith (tsmith@chef.io)
# Copyright:: Copyright (c) 2009-2026 Progress Software Corporation and/or its subsidiaries or affiliates. All Rights Reserved.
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
require "ohai/mixin/dmi_decode"

describe Ohai::Mixin::DmiDecode, "guest_from_dmi_data" do
  let(:mixin) { Object.new.extend(described_class) }

  # for the full DMI data used in these tests see https://github.com/chef/dmidecode_collection
  # the fields here are manufacturer, product, and version as passed to #guest_from_dmi_data
  {
    xen: ["Xen", "HVM domU", "4.2.amazon"],
    vmware: ["VMware, Inc.", "VMware Virtual Platform", "None"],
    hyperv: ["Microsoft", "Virtual Machine", "7.0"],
    amazonec2: ["Amazon EC2", "c5n.large", "Not Specified"],
    veertu: ["Veertu", "Veertu", "Not Specified"],
    parallels: ["Parallels Software International Inc.", "Parallels Virtual Platform", "None"],
    apple: ["Apple Inc.", "Apple Virtualization Generic Platform", "1"],
    vbox: ["Oracle Corporation", "VirtualBox", "1.2"],
    openstack: ["OpenStack Foundation", "", "15.1.5"],
    kvm: ["Red Hat", "KVM", "RHEL 7.0.0 PC (i440FX + PIIX, 1996"],
    bhyve: ["", "BHYVE", "1.0"],
  }.each_pair do |hypervisor, values|
    describe "when passed #{hypervisor} dmi data" do
      it "returns '#{hypervisor}'" do
        expect(mixin.guest_from_dmi_data(values[0], values[1], values[2])).to eq(hypervisor.to_s)
      end
    end
  end

  describe "when passed Apple hardware dmi data" do
    it "returns nil for a Mac running Linux directly" do
      expect(mixin.guest_from_dmi_data("Apple Inc.", "MacBookPro18,3", "1.0")).to be_nil
    end
  end

  describe "when passed Microsoft dmi data without a product name" do
    it "returns nil instead of raising" do
      expect(mixin.guest_from_dmi_data("Microsoft Corporation", nil, nil)).to be_nil
    end
  end

  describe "when passed Redhat's Openstack varient dmi data" do
    it "returns 'openstack'" do
      expect(mixin.guest_from_dmi_data("Red Hat Inc.", "OpenStack Nova", "2014.1.2-1.el6")).to eq("openstack")
    end
  end

  describe "When running on RHEV Hypervisor" do
    it "returns 'kvm'" do
      expect(mixin.guest_from_dmi_data("Red Hat", "RHEV Hypervisor", "6.7-20150911.0.el6ev")).to eq("kvm")
    end
  end

  describe "When the manufactuer is 'QEMU'" do
    it "return kvm" do
      expect(mixin.guest_from_dmi_data("QEMU", "", "")).to eq("kvm")
    end
  end

  describe "returns nil if manufactuer is 'Microsoft', but product is not 'Virtual Machine'" do
    it "returns nil" do
      expect(mixin.guest_from_dmi_data("Microsoft", "Zune", "2018")).to be_nil
    end
  end

  describe "When running on an unkown system" do
    it "returns nil" do
      expect(mixin.guest_from_dmi_data("TimCorp", "SuperServer", "2018")).to be_nil
    end
  end

  # systemd treats an "Amazon EC2" product name containing ".metal" followed
  # by the end or "-" as bare metal:
  # https://github.com/systemd/systemd/blob/3c26737bd6e24ba7e2fbeccd992ce5449d3f2ebd/src/basic/virt.c#L265-L293
  %w{m5.metal m7i.metal-24xl}.each do |instance_type|
    describe "when passed EC2 #{instance_type} bare metal dmi data" do
      it "returns nil" do
        expect(mixin.guest_from_dmi_data("Amazon EC2", instance_type, "Not Specified")).to be_nil
      end
    end
  end
end
