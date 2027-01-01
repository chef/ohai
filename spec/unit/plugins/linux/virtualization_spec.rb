#
# Author:: Thom May (<thom@clearairturbulence.org>)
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

describe Ohai::System, "Linux virtualization platform" do
  let(:plugin) { get_plugin("linux/virtualization") }

  before do
    allow(plugin).to receive(:collect_os).and_return(:linux)

    # default to all requested plugins not existing
    allow(plugin).to receive(:file_exist?).with("/proc/xen").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/proc/xen/capabilities").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/sys/hypervisor/type").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/proc/modules").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/proc/cpuinfo").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/var/lib/hyperv/.kvp_pool_3").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/proc/self/status").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/proc/bc/0").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/proc/vz").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/.dockerenv").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/sys/devices/virtual/misc/kvm").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/dev/lxd/sock").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/var/lib/lxd/devlxd").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/var/snap/lxd/common/lxd/devlxd").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/proc/1/environ").and_return(false)
    %w{sys_vendor product_name product_version}.each do |name|
      allow(plugin).to receive(:file_exist?).with("/sys/class/dmi/id/#{name}").and_return(false)
    end

    # default the which wrappers to nil
    allow(plugin).to receive(:which).with("lxc-start").and_return(nil)
    allow(plugin).to receive(:which).with("docker").and_return(nil)
    allow(plugin).to receive(:which).with("podman").and_return(nil)
    allow(plugin).to receive(:nova_exists?).and_return(false)
    allow(plugin).to receive(:file_exist?).with("/proc/self/mountinfo").and_return(false)
  end

  describe "when we are checking for xen" do
    it "sets xen guest if /proc/xen exists but /proc/xen/capabilities does not" do
      expect(plugin).to receive(:file_exist?).with("/proc/xen").and_return(true)
      expect(plugin).to receive(:file_exist?).with("/proc/xen/capabilities").and_return(false)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("xen")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:xen]).to eq("guest")
    end

    it "sets xen host if /proc/xen/capabilities contains control_d " do
      expect(plugin).to receive(:file_exist?).with("/proc/xen").and_return(true)
      expect(plugin).to receive(:file_exist?).with("/proc/xen/capabilities").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/xen/capabilities").and_return("control_d")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("xen")
      expect(plugin[:virtualization][:role]).to eq("host")
      expect(plugin[:virtualization][:systems][:xen]).to eq("host")
    end

    it "sets xen guest if /proc/xen/capabilities exists but is empty" do
      expect(plugin).to receive(:file_exist?).with("/proc/xen").and_return(true)
      expect(plugin).to receive(:file_exist?).with("/proc/xen/capabilities").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/xen/capabilities").and_return("")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("xen")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:xen]).to eq("guest")
    end

    it "does not set virtualization if xen isn't there" do
      expect(plugin).to receive(:file_exist?).at_least(:once).and_return(false)
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end
  end

  describe "when we are checking for docker" do
    it "sets docker host if docker binary exists" do
      allow(plugin).to receive(:which).with("docker").and_return(true)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("docker")
      expect(plugin[:virtualization][:role]).to eq("host")
      expect(plugin[:virtualization][:systems][:docker]).to eq("host")
    end
  end

  # every example runs the device tree check, so default it to a system without one
  before do
    allow(plugin).to receive(:file_exist?).with("/proc/device-tree").and_return(false)
  end

  describe "when we are checking the device tree" do
    # Device tree string properties are NUL-terminated, and a list of strings
    # is several of them back to back. The values are the ones the hypervisors
    # write: QEMU's hw/ppc/spapr.c and hw/arm/virt.c, kvmtool's arm64/fdt.c,
    # the Xen binding example in the kernel's
    # Documentation/devicetree/bindings/arm/xen.txt, and the VMware value from
    # virt-what 1.27's tests/esx-arm.
    def device_tree(nodes:, compatible: nil, hypervisor: nil)
      allow(plugin).to receive(:file_exist?).with("/proc/device-tree").and_return(true)
      allow(plugin).to receive(:file_exist?).with("/proc/device-tree/hypervisor/compatible").and_return(!hypervisor.nil?)
      allow(plugin).to receive(:file_read).with("/proc/device-tree/hypervisor/compatible").and_return(hypervisor)
      allow(plugin).to receive(:file_exist?).with("/proc/device-tree/compatible").and_return(!compatible.nil?)
      allow(plugin).to receive(:file_read).with("/proc/device-tree/compatible").and_return(compatible)
      allow(plugin).to receive(:dir_glob).with("/proc/device-tree/*").and_return(nodes.map { |n| "/proc/device-tree/#{n}" })
    end

    it "sets kvm guest from a linux,kvm hypervisor node (QEMU pseries under KVM)" do
      device_tree(nodes: %w{compatible hypervisor model}, compatible: "qemu,pseries\0", hypervisor: "linux,kvm\0")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("kvm")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:kvm]).to eq("guest")
    end

    it "sets xen guest from a xen hypervisor node" do
      device_tree(nodes: %w{chosen compatible hypervisor}, hypervisor: "xen,xen-4.3\0xen,xen\0")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("xen")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:xen]).to eq("guest")
    end

    it "sets vmware guest from a vmware hypervisor node" do
      device_tree(nodes: %w{chosen compatible hypervisor}, hypervisor: "vmware\0")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("vmware")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:vmware]).to eq("guest")
    end

    it "sets kvm guest from QEMU's fw-cfg node on the arm virt machine" do
      device_tree(nodes: %w{chosen compatible fw-cfg@9020000 model timer}, compatible: "linux,dummy-virt\0")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("kvm")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:kvm]).to eq("guest")
    end

    it "sets kvm guest from QEMU's pseries machine without KVM" do
      device_tree(nodes: %w{compatible model}, compatible: "qemu,pseries\0")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("kvm")
      expect(plugin[:virtualization][:systems][:kvm]).to eq("guest")
    end

    it "sets vm-other guest for a linux,dummy-virt machine without fw-cfg (kvmtool)" do
      device_tree(nodes: %w{aliases chosen compatible cpus memory psci}, compatible: "linux,dummy-virt\0")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("vm-other")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems]["vm-other"]).to eq("guest")
    end

    it "does not set virtualization for a Raspberry Pi 4's device tree" do
      # compatible from the kernel's arch/arm/boot/dts/broadcom/bcm2711-rpi-4-b.dts
      device_tree(nodes: %w{aliases chosen compatible cpus memory@0 model}, compatible: "raspberrypi,4-model-b\0brcm,bcm2711\0")
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end

    it "leaves a guest found in DMI alone" do
      # dmidecode System Information from virt-what 1.27's tests/qemu-smbios-kvm
      plugin[:dmi] = { system: { manufacturer: "QEMU", product_name: "KVM Virtual Machine", version: "1.0" } }
      expect(plugin).not_to receive(:guest_from_device_tree)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("kvm")
      expect(plugin[:virtualization][:systems][:kvm]).to eq("guest")
    end
  end

  describe "when we are checking for podman" do
    it "sets podman host if podman binary exists" do
      allow(plugin).to receive(:which).with("podman").and_return(true)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("podman")
      expect(plugin[:virtualization][:role]).to eq("host")
      expect(plugin[:virtualization][:systems][:podman]).to eq("host")
    end
  end

  describe "when we are checking for openstack" do
    it "sets openstack host if nova binary exists" do
      allow(plugin).to receive(:nova_exists?).and_return("/usr/bin/nova")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("openstack")
      expect(plugin[:virtualization][:role]).to eq("host")
      expect(plugin[:virtualization][:systems][:openstack]).to eq("host")
    end
  end

  describe "when /sys/hypervisor/type is xen" do
    # feature words are built from XENFEAT bit numbers
    # (xen/include/public/features.h: XENFEAT_dom0 is 11), not recorded
    before do
      allow(plugin).to receive(:file_exist?).with("/sys/hypervisor/type").and_return(true)
      allow(plugin).to receive(:file_read).with("/sys/hypervisor/type").and_return("xen\n")
      allow(plugin).to receive(:file_exist?).with("/sys/hypervisor/properties/features").and_return(true)
    end

    it "sets xen guest when XENFEAT_dom0 is not set" do
      allow(plugin).to receive(:file_read).with("/sys/hypervisor/properties/features").and_return(format("%08x\n", 1 << 0))
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("xen")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:xen]).to eq("guest")
    end

    it "sets xen host when XENFEAT_dom0 is set" do
      allow(plugin).to receive(:file_read).with("/sys/hypervisor/properties/features").and_return(format("%08x\n", (1 << 11) | (1 << 0)))
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("xen")
      expect(plugin[:virtualization][:role]).to eq("host")
      expect(plugin[:virtualization][:systems][:xen]).to eq("host")
    end
  end

  describe "when we are checking for kvm" do
    it "sets kvm guest if /sys/devices/virtual/misc/kvm exists & hypervisor cpu feature is present" do
      allow(plugin).to receive(:file_exist?).with("/sys/devices/virtual/misc/kvm").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/cpuinfo").and_return("fpu vme de pse tsc msr pae mce cx8 apic sep mtrr pge mca cmov pat pse36 clflush mmx fxsr sse sse2 ss syscall nx rdtscp lm constant_tsc arch_perfmon rep_good nopl pni vmx ssse3 cx16 sse4_1 sse4_2 x2apic popcnt hypervisor lahf_lm vnmi ept tsc_adjust")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("kvm")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:kvm]).to eq("guest")
    end

    it "sets kvm host if /sys/devices/virtual/misc/kvm exists & hypervisor cpu feature is not present" do
      allow(plugin).to receive(:file_exist?).with("/sys/devices/virtual/misc/kvm").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/cpuinfo").and_return("fpu vme de pse tsc msr pae mce cx8 apic sep mtrr pge mca cmov pat pse36 clflush dts acpi mmx fxsr sse sse2 ss ht tm pbe syscall nx rdtscp lm constant_tsc arch_perfmon pebs bts rep_good nopl xtopology nonstop_tsc aperfmperf pni dtes64 monitor ds_cpl vmx est tm2 ssse3 cx16 xtpr pdcm dca sse4_1 sse4_2 popcnt lahf_lm ida dtherm tpr_shadow vnmi flexpriority ept vpid")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("kvm")
      expect(plugin[:virtualization][:role]).to eq("host")
      expect(plugin[:virtualization][:systems][:kvm]).to eq("host")
    end

    it "sets kvm guest if /proc/cpuinfo contains QEMU Virtual CPU" do
      expect(plugin).to receive(:file_exist?).with("/proc/cpuinfo").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/cpuinfo").and_return("QEMU Virtual CPU")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("kvm")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:kvm]).to eq("guest")
    end

    it "sets kvm guest if /proc/cpuinfo contains Common KVM processor" do
      expect(plugin).to receive(:file_exist?).with("/proc/cpuinfo").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/cpuinfo").and_return("Common KVM processor")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("kvm")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:kvm]).to eq("guest")
    end

    it "sets kvm guest if /proc/cpuinfo contains Common 32-bit KVM processor" do
      expect(plugin).to receive(:file_exist?).with("/proc/cpuinfo").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/cpuinfo").and_return("Common 32-bit KVM processor")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("kvm")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:kvm]).to eq("guest")
    end

    it "sets kvm guest if /proc/cpuinfo contains nested CPU w/ lscpu and full virt" do
      expect(plugin).to receive(:file_exist?).with("/proc/cpuinfo").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/cpuinfo").and_return("Intel Core Processor (Haswell, no TSX, IBRS)")
      plugin[:cpu] = {
                        hypervisor_vendor: "KVM",
                        virtualization_type: "full",
                     }
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("kvm")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:kvm]).to eq("guest")
    end

    it "sets kvm guest if /proc/cpuinfo contains nested CPU w/ lscpu and para virt" do
      expect(plugin).to receive(:file_exist?).with("/proc/cpuinfo").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/cpuinfo").and_return("Intel Core Processor (Haswell, no TSX, IBRS)")
      plugin[:cpu] = {
                        hypervisor_vendor: "KVM",
                        virtualization_type: "para",
                     }
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("kvm")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:kvm]).to eq("guest")
    end
    it "does not set virtualization if kvm isn't there" do
      expect(plugin).to receive(:file_exist?).at_least(:once).and_return(false)
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end
  end

  describe "when kvm is loaded in a Hyper-V guest with nested virtualization" do
    before do
      allow(plugin).to receive(:file_exist?).with("/sys/devices/virtual/misc/kvm").and_return(true)
      # the guest CPU flags used by the kvm guest example above (vmx and hypervisor)
      allow(plugin).to receive(:file_read).with("/proc/cpuinfo").and_return("fpu vme de pse tsc msr pae mce cx8 apic sep mtrr pge mca cmov pat pse36 clflush mmx fxsr sse sse2 ss syscall nx rdtscp lm constant_tsc arch_perfmon rep_good nopl pni vmx ssse3 cx16 sse4_1 sse4_2 x2apic popcnt hypervisor lahf_lm vnmi ept tsc_adjust")
      # lscpu's "Hypervisor vendor:" on a Hyper-V guest
      # (util-linux sys-utils/lscpu.c hv_vendors)
      plugin[:cpu] = Mash.new(hypervisor_vendor: "Microsoft", virtualization_type: "full")
      # https://github.com/chef/dmidecode_collection/blob/main/azure
      plugin[:dmi] = Mash.new(system: { manufacturer: "Microsoft Corporation", product_name: "Virtual Machine", version: "7.0" })
    end

    it "reports a KVM host inside a Hyper-V guest" do
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("hyperv")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems]).to eq("hyperv" => "guest", "kvm" => "host")
    end
  end

  describe "when we are checking for VirtualBox" do
    it "sets vbox host if /proc/modules contains vboxdrv" do
      expect(plugin).to receive(:file_exist?).with("/proc/modules").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/modules").and_return("vboxdrv 268268 3 vboxnetadp,vboxnetflt")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("vbox")
      expect(plugin[:virtualization][:role]).to eq("host")
      expect(plugin[:virtualization][:systems][:vbox]).to eq("host")
    end

    it "sets vbox gues if /proc/modules contains vboxguest" do
      expect(plugin).to receive(:file_exist?).with("/proc/modules").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/modules").and_return("vboxguest 214901 2 vboxsf, Live 0xffffffffa00db000 (OF)")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("vbox")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:vbox]).to eq("guest")
    end

    it "does not set virtualization if vbox isn't there" do
      expect(plugin).to receive(:file_exist?).at_least(:once).and_return(false)
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end
  end

  # every example runs the generic fallbacks, so default them to a host
  # without the SMBIOS raw entry, in the initial PID namespace
  before do
    allow(plugin).to receive(:file_exist?).with("/sys/firmware/dmi/entries/0-0/raw").and_return(false)
    allow(File).to receive(:readlink).and_call_original
    allow(File).to receive(:readlink).with("/proc/self/ns/pid").and_return("pid:[4026531836]")
  end

  describe "when nothing names the hypervisor or container manager" do
    # dmidecode's BIOS characteristics from an Ubuntu 24.04 guest on Apple's
    # Virtualization.framework; only the BIOS record is used so the system
    # strings can't identify it
    let(:vm_bios) do
      { bios: { all_records: [{ "Vendor" => "Apple Inc.",
                                "Version" => "2167.0.0.0.0",
                                "Characteristics" => {
                                  "PCI is supported" => nil,
                                  "BIOS is upgradeable" => nil,
                                  "BIOS shadowing is allowed" => nil,
                                  "Boot from CD is supported" => nil,
                                  "Selectable boot is supported" => nil,
                                  "Targeted content distribution is supported" => nil,
                                  "UEFI is supported" => nil,
                                  "System is a virtual machine" => nil,
                                } }] } }
    end

    # /sys/firmware/dmi/entries/0-0/raw from the same guest: byte 1 is the
    # length (0x1a) and byte 0x13 is 0x1c, with the virtual machine bit 0x10 set
    let(:vm_raw) do
      %w{00 1a 05 00 01 02 00 00 03 0f 80 98 01 00 00 00 00 00 00 1c ff ff ff ff 01 00 41 70 70 6c 65 20
         49 6e 63 2e 00 32 31 36 37 2e 30 2e 30 2e 30 2e 30 00 31 30 2f 30 33 2f 32 30 32 36 00 00}.map(&:hex).pack("C*")
    end

    it "sets vm-other guest from dmidecode's System is a virtual machine" do
      plugin[:dmi] = vm_bios
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("vm-other")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems]["vm-other"]).to eq("guest")
    end

    it "sets vm-other guest from the SMBIOS raw entry without dmidecode" do
      allow(plugin).to receive(:file_exist?).with("/sys/firmware/dmi/entries/0-0/raw").and_return(true)
      allow(plugin).to receive(:file_read).with("/sys/firmware/dmi/entries/0-0/raw").and_return(vm_raw)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("vm-other")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems]["vm-other"]).to eq("guest")
    end

    it "does not set virtualization when the SMBIOS raw entry needs root" do
      allow(plugin).to receive(:file_exist?).with("/sys/firmware/dmi/entries/0-0/raw").and_return(true)
      allow(plugin).to receive(:file_read).with("/sys/firmware/dmi/entries/0-0/raw").and_raise(Errno::EACCES)
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end

    it "does not set virtualization for physical hardware's BIOS characteristics" do
      # dmidecode BIOS Information from virt-what 1.27's tests/baremetal (a ThinkPad T510)
      plugin[:dmi] = { bios: { all_records: [{ "Vendor" => "LENOVO",
                                               "Characteristics" => {
                                                 "PCI is supported" => nil,
                                                 "PC Card (PCMCIA) is supported" => nil,
                                                 "PNP is supported" => nil,
                                                 "BIOS is upgradeable" => nil,
                                                 "BIOS shadowing is allowed" => nil,
                                                 "ESCD support is available" => nil,
                                                 "Boot from CD is supported" => nil,
                                                 "Selectable boot is supported" => nil,
                                                 "EDD is supported" => nil,
                                                 "ACPI is supported" => nil,
                                                 "USB legacy is supported" => nil,
                                                 "BIOS boot specification is supported" => nil,
                                                 "Targeted content distribution is supported" => nil,
                                               } }] } }
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end

    it "leaves a hypervisor found in DMI alone" do
      # dmidecode System Information from virt-what 1.27's tests/qemu-smbios-kvm
      plugin[:dmi] = vm_bios.merge(system: { manufacturer: "QEMU", product_name: "KVM Virtual Machine", version: "1.0" })
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("kvm")
      expect(plugin[:virtualization][:systems]).not_to have_key("vm-other")
    end

    # readlink /proc/self/ns/pid in the same guest, under `unshare -fp --mount-proc`
    it "sets container-other guest outside the initial PID namespace" do
      allow(File).to receive(:readlink).with("/proc/self/ns/pid").and_return("pid:[4026532426]")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("container-other")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems]["container-other"]).to eq("guest")
    end

    it "sets container-other over vm-other when both apply" do
      plugin[:dmi] = vm_bios
      allow(File).to receive(:readlink).with("/proc/self/ns/pid").and_return("pid:[4026532426]")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("container-other")
      expect(plugin[:virtualization][:systems]["vm-other"]).to eq("guest")
      expect(plugin[:virtualization][:systems]["container-other"]).to eq("guest")
    end

    it "leaves a container found by name alone" do
      allow(File).to receive(:readlink).with("/proc/self/ns/pid").and_return("pid:[4026532426]")
      allow(plugin).to receive(:file_exist?).with("/.dockerenv").and_return(true)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("docker")
      expect(plugin[:virtualization][:systems]).not_to have_key("container-other")
    end

    it "does not set virtualization when /proc/self/ns/pid can't be read" do
      allow(File).to receive(:readlink).with("/proc/self/ns/pid").and_raise(Errno::ENOENT)
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end
  end

  describe "when we are parsing DMI data" do

    it "sets virtualization attributes if the appropriate DMI data is present" do
      plugin[:dmi] = { system: {
                                  manufacturer: "Amazon EC2",
                                  product_name: "c5n.large",
                                  version: nil,
                               },
                     }
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("amazonec2")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:amazonec2]).to eq("guest")
    end

    it "sets empty virtualization attributes if nothing is detected" do
      plugin[:dmi] = { system: {
                                  manufacturer: "Supermicro",
                                  product_name: "X10SLH-N6-ST031",
                                  version: "0123456789",
                               },
                     }
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end
  end

  describe "when the Hyper-V KVP pool has no HostName record" do
    it "detects a hyperv guest without a hypervisor_host" do
      allow(plugin).to receive(:file_exist?).with("/var/lib/hyperv/.kvp_pool_3").and_return(true)
      allow(plugin).to receive(:file_read).with("/var/lib/hyperv/.kvp_pool_3").and_return("")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("hyperv")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization]).not_to have_key("hypervisor_host")
    end
  end

  describe "when we are checking for Hyper-V guest and the hostname of the host" do
    it "sets Hyper-V guest if /var/lib/hyperv/.kvp_pool_3 contains hyper_v.example.com" do
      expect(plugin).to receive(:file_exist?).with("/var/lib/hyperv/.kvp_pool_3").and_return(true)
      allow(plugin).to receive(:file_read).with("/var/lib/hyperv/.kvp_pool_3").and_return("HostNamehyper_v.example.comHostingSystemEditionId")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("hyperv")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems]["hyperv"]).to eq("guest")
      expect(plugin[:virtualization]["hypervisor_host"]).to eq("hyper_v.example.com")
    end
  end

  describe "when we are checking for Linux-VServer" do
    it "sets Linux-VServer host if /proc/self/status contains s_context: 0" do
      expect(plugin).to receive(:file_exist?).with("/proc/self/status").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/status").and_return("s_context: 0")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("linux-vserver")
      expect(plugin[:virtualization][:role]).to eq("host")
      expect(plugin[:virtualization][:systems]["linux-vserver"]).to eq("host")
    end

    it "sets Linux-VServer host if /proc/self/status contains VxID: 0" do
      expect(plugin).to receive(:file_exist?).with("/proc/self/status").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/status").and_return("VxID: 0")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("linux-vserver")
      expect(plugin[:virtualization][:role]).to eq("host")
      expect(plugin[:virtualization][:systems]["linux-vserver"]).to eq("host")
    end

    it "sets Linux-VServer host if /proc/self/status contains multiple space VxID:   0" do
      expect(plugin).to receive(:file_exist?).with("/proc/self/status").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/status").and_return("VxID:   0")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("linux-vserver")
      expect(plugin[:virtualization][:role]).to eq("host")
      expect(plugin[:virtualization][:systems]["linux-vserver"]).to eq("host")
    end

    it "sets Linux-VServer host if /proc/self/status contains tabbed VxID:\t0" do
      expect(plugin).to receive(:file_exist?).with("/proc/self/status").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/status").and_return("VxID:\t0")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("linux-vserver")
      expect(plugin[:virtualization][:role]).to eq("host")
      expect(plugin[:virtualization][:systems]["linux-vserver"]).to eq("host")
    end

    it "sets Linux-VServer guest if /proc/self/status contains s_context > 0" do
      expect(plugin).to receive(:file_exist?).with("/proc/self/status").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/status").and_return("s_context: 2")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("linux-vserver")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems]["linux-vserver"]).to eq("guest")
    end

    it "sets Linux-VServer guest if /proc/self/status contains VxID > 0" do
      expect(plugin).to receive(:file_exist?).with("/proc/self/status").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/status").and_return("VxID: 2")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("linux-vserver")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems]["linux-vserver"]).to eq("guest")
    end

    it "does not set virtualization if Linux-VServer isn't there" do
      expect(plugin).to receive(:file_exist?).at_least(:once).and_return(false)
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end
  end

  describe "when we are checking for openvz" do
    it "sets openvz host if /proc/bc/0 exists" do
      expect(plugin).to receive(:file_exist?).with("/proc/bc/0").and_return(true)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("openvz")
      expect(plugin[:virtualization][:role]).to eq("host")
      expect(plugin[:virtualization][:systems][:openvz]).to eq("host")
    end

    it "sets openvz guest if /proc/bc/0 does not exist and /proc/vz exists" do
      expect(plugin).to receive(:file_exist?).with("/proc/bc/0").and_return(false)
      expect(plugin).to receive(:file_exist?).with("/proc/vz").and_return(true)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("openvz")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:openvz]).to eq("guest")
    end

    it "does not set virtualization if openvz isn't there" do
      expect(plugin).to receive(:file_exist?).with("/proc/bc/0").and_return(false)
      expect(plugin).to receive(:file_exist?).with("/proc/vz").and_return(false)
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end
  end

  describe "when we are checking for lxd" do
    it "sets lxc guest if /dev/lxd/sock exists" do
      expect(plugin).to receive(:file_exist?).with("/dev/lxd/sock").and_return(true)

      plugin.run
      expect(plugin[:virtualization][:system]).to eq("lxd")
      expect(plugin[:virtualization][:role]).to eq("guest")
    end

    it "sets lxd host if /var/lib/lxd/devlxd exists" do
      expect(plugin).to receive(:file_exist?).with("/var/lib/lxd/devlxd").and_return(true)

      plugin.run
      expect(plugin[:virtualization][:system]).to eq("lxd")
      expect(plugin[:virtualization][:role]).to eq("host")
    end

    it "sets lxd host if /var/snap/lxd/common/lxd/devlxd exists" do
      expect(plugin).to receive(:file_exist?).with("/var/snap/lxd/common/lxd/devlxd").and_return(true)

      plugin.run
      expect(plugin[:virtualization][:system]).to eq("lxd")
      expect(plugin[:virtualization][:role]).to eq("host")
    end
  end

  describe "when we are checking for lxc" do
    it "sets lxc guest if /proc/self/cgroup exist and there are /lxc/<hexadecimal> mounts" do
      self_cgroup = <<~CGROUP
        8:blkio:/lxc/baa660ed81bc81d262ac6e19486142aeec5fce2043e2a173eb2505c6fbed89bc
        7:net_cls:/lxc/baa660ed81bc81d262ac6e19486142aeec5fce2043e2a173eb2505c6fbed89bc
        6:freezer:/lxc/baa660ed81bc81d262ac6e19486142aeec5fce2043e2a173eb2505c6fbed89bc
        5:devices:/lxc/baa660ed81bc81d262ac6e19486142aeec5fce2043e2a173eb2505c6fbed89bc
        4:memory:/lxc/baa660ed81bc81d262ac6e19486142aeec5fce2043e2a173eb2505c6fbed89bc
        3:cpuacct:/lxc/baa660ed81bc81d262ac6e19486142aeec5fce2043e2a173eb2505c6fbed89bc
        2:cpu:/lxc/baa660ed81bc81d262ac6e19486142aeec5fce2043e2a173eb2505c6fbed89bc
        1:cpuset:/
      CGROUP
      expect(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return(self_cgroup)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("lxc")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:lxc]).to eq("guest")
    end

    it "sets lxc guest if /proc/self/cgroup exist and there are /lxc/<name> mounts" do
      self_cgroup = <<~CGROUP
        8:blkio:/lxc/vanilla
        7:net_cls:/lxc/vanilla
        6:freezer:/lxc/vanilla
        5:devices:/lxc/vanilla
        4:memory:/lxc/vanilla
        3:cpuacct:/lxc/vanilla
        2:cpu:/lxc/vanilla
        1:cpuset:/lxc/vanilla
      CGROUP
      expect(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return(self_cgroup)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("lxc")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:lxc]).to eq("guest")
    end

    it "sets not set anything if /proc/self/cgroup exist and the cgroup is named arbitrarily, it isn't necessarily lxc." do
      self_cgroup = <<~CGROUP
        8:blkio:/Charlie
        7:net_cls:/Charlie
        6:freezer:/Charlie
        5:devices:/Charlie
        4:memory:/Charlie
        3:cpuacct:/Charlie
        2:cpu:/Charlie
        1:cpuset:/Charlie
      CGROUP
      allow(plugin).to receive(:file_read).with("/proc/1/environ").and_return("")
      expect(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return(self_cgroup)
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end

    context "/proc/self/cgroup only has / mounts" do
      before do
        self_cgroup = <<~CGROUP
          8:blkio:/
          7:net_cls:/
          6:freezer:/
          5:devices:/
          4:memory:/
          3:cpuacct:/
          2:cpu:/
          1:cpuset:/
        CGROUP
        expect(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
        allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return(self_cgroup)
        allow(plugin).to receive(:file_read).with("/proc/1/environ").and_return("")
      end

      it "sets lxc host if lxc-start exists" do
        allow(plugin).to receive(:which).with("lxc-start").and_return("/usr/bin/lxc-start")
        plugin.run
        expect(plugin[:virtualization][:system]).to eq("lxc")
        expect(plugin[:virtualization][:role]).to eq("host")
        expect(plugin[:virtualization][:systems][:lxc]).to eq("host")
      end

      it "does not set the old virtualization attributes if they are already set" do
        allow(plugin).to receive(:which).with("lxc-start").and_return("/usr/bin/lxc-start")
        plugin[:virtualization] = Mash.new
        plugin[:virtualization][:system] = "the cloud"
        plugin[:virtualization][:role] = "cumulonimbus"
        plugin.run
        expect(plugin[:virtualization][:system]).not_to eq("lxc")
        expect(plugin[:virtualization][:role]).not_to eq("host")
      end

      it "does not set lxc host if lxc-start does not exist" do
        plugin.run
        expect(plugin[:virtualization][:system]).to be_nil
        expect(plugin[:virtualization][:role]).to be_nil
        expect(plugin[:virtualization]).to eq({ "systems" => {} })
      end

      it "sets lxc guest if /proc/1/environ has lxccontainer string in it" do
        one_environ = "container=lxccontainer_ttys=/dev/pts/0 /dev/pts/1 /dev/pts/2 /dev/pts/3".chomp
        allow(plugin).to receive(:file_read).with("/proc/1/environ").and_return(one_environ)
        plugin.run
        expect(plugin[:virtualization][:system]).to eq("lxc")
        expect(plugin[:virtualization][:role]).to eq("guest")
      end

    end

    it "does not set virtualization if /proc/self/cgroup isn't there" do
      expect(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(false)
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end
  end

  describe "when /proc/1/environ is not readable (not running as root)" do
    before do
      allow(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return("0::/user.slice/user-1000.slice/session-3.scope\n")
      allow(plugin).to receive(:file_read).with("/proc/1/environ").and_raise(Errno::EACCES, "/proc/1/environ")
    end

    it "still runs the remaining container checks" do
      allow(plugin).to receive(:file_exist?).with("/.dockerenv").and_return(true)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("docker")
      expect(plugin[:virtualization][:role]).to eq("guest")
    end
  end

  describe "when we are checking for systemd-nspawn" do
    it "sets nspawn guest if /proc/1/environ has nspawn string in it" do
      allow(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
      one_environ = "container=systemd-nspawn_ttys=/dev/pts/0 /dev/pts/1 /dev/pts/2 /dev/pts/3".chomp
      allow(plugin).to receive(:file_read).with("/proc/1/environ").and_return(one_environ)
      allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return("")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("nspawn")
      expect(plugin[:virtualization][:role]).to eq("guest")
    end
  end

  describe "when we are checking for podman" do
    it "sets podman guest if /proc/1/environ has podman string in it" do
      allow(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
      one_environ = "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/binTERM=xtermcontainer=podmanHOSTNAME=8a97c663f060HOME=/root".chomp
      allow(plugin).to receive(:file_read).with("/proc/1/environ").and_return(one_environ)
      allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return("")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("podman")
      expect(plugin[:virtualization][:role]).to eq("guest")
    end
  end

  # every example runs the WSL check, so default it to a non-WSL system
  before do
    allow(plugin).to receive(:file_exist?).with("/proc/sys/kernel/osrelease").and_return(false)
    allow(plugin).to receive(:file_exist?).with("/proc/sys/fs/binfmt_misc/WSLInterop").and_return(false)
  end

  describe "when we are checking for WSL" do
    # kernel releases reported by WSL users in microsoft/WSL#42306 (WSL 2),
    # microsoft/WSL#5404 (WSL 2's first 4.19 kernel) and microsoft/WSL#6105 (WSL 1)
    def kernel_release(release)
      allow(plugin).to receive(:file_exist?).with("/proc/sys/kernel/osrelease").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/sys/kernel/osrelease").and_return("#{release}\n")
    end

    it "sets wsl and hyperv guest on WSL 2" do
      kernel_release("6.6.87.2-microsoft-standard-WSL2")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("wsl")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:wsl]).to eq("guest")
      expect(plugin[:virtualization][:systems][:hyperv]).to eq("guest")
    end

    it "sets wsl and hyperv guest on WSL 2's 4.19 kernel, which has no WSL2 suffix" do
      kernel_release("4.19.104-microsoft-standard")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("wsl")
      expect(plugin[:virtualization][:systems][:wsl]).to eq("guest")
      expect(plugin[:virtualization][:systems][:hyperv]).to eq("guest")
    end

    it "sets wsl guest but not hyperv on WSL 1, which is not a VM" do
      kernel_release("4.4.0-18362-Microsoft")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("wsl")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:wsl]).to eq("guest")
      expect(plugin[:virtualization][:systems]).not_to have_key(:hyperv)
    end

    it "sets wsl and hyperv guest from WSLInterop when WSL 2 boots a custom kernel" do
      kernel_release("6.12.0")
      allow(plugin).to receive(:file_exist?).with("/proc/sys/fs/binfmt_misc/WSLInterop").and_return(true)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("wsl")
      expect(plugin[:virtualization][:systems][:wsl]).to eq("guest")
      expect(plugin[:virtualization][:systems][:hyperv]).to eq("guest")
    end

    it "reports wsl over the kvm guest that nested virtualization suggests" do
      kernel_release("6.6.87.2-microsoft-standard-WSL2")
      allow(plugin).to receive(:file_exist?).with("/sys/devices/virtual/misc/kvm").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/cpuinfo").and_return("fpu vme de pse hypervisor")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("wsl")
      expect(plugin[:virtualization][:role]).to eq("guest")
    end

    it "keeps a docker container running on WSL 2 as the system" do
      kernel_release("6.6.87.2-microsoft-standard-WSL2")
      allow(plugin).to receive(:file_exist?).with("/.dockerenv").and_return(true)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("docker")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:docker]).to eq("guest")
      expect(plugin[:virtualization][:systems][:wsl]).to eq("guest")
    end

    it "does not set wsl for other kernels" do
      kernel_release("6.1.0-37-amd64")
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end
  end

  describe "when we are checking for docker" do
    it "sets docker guest if /proc/self/cgroup exist and there are /docker/<hexadecimal> mounts" do
      self_cgroup = <<~CGROUP
        8:blkio:/docker/baa660ed81bc81d262ac6e19486142aeec5fce2043e2a173eb2505c6fbed89bc
        7:net_cls:/docker/baa660ed81bc81d262ac6e19486142aeec5fce2043e2a173eb2505c6fbed89bc
        6:freezer:/docker/baa660ed81bc81d262ac6e19486142aeec5fce2043e2a173eb2505c6fbed89bc
        5:devices:/docker/baa660ed81bc81d262ac6e19486142aeec5fce2043e2a173eb2505c6fbed89bc
        4:memory:/docker/baa660ed81bc81d262ac6e19486142aeec5fce2043e2a173eb2505c6fbed89bc
        3:cpuacct:/docker/baa660ed81bc81d262ac6e19486142aeec5fce2043e2a173eb2505c6fbed89bc
        2:cpu:/docker/baa660ed81bc81d262ac6e19486142aeec5fce2043e2a173eb2505c6fbed89bc
        1:cpuset:/
      CGROUP
      allow(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return(self_cgroup)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("docker")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:docker]).to eq("guest")
    end

    it "sets docker guest if /proc/self/cgroup exist and there are /docker/<name> mounts" do
      self_cgroup = <<~CGROUP
        8:blkio:/docker/vanilla
        7:net_cls:/docker/vanilla
        6:freezer:/docker/vanilla
        5:devices:/docker/vanilla
        4:memory:/docker/vanilla
        3:cpuacct:/docker/vanilla
        2:cpu:/docker/vanilla
        1:cpuset:/docker/vanilla
      CGROUP
      allow(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return(self_cgroup)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("docker")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:docker]).to eq("guest")
    end

    it "sets docker guest if /proc/self/cgroup exist and there are /docker/docker-ce/<hexadecimal> mounts" do
      self_cgroup = <<~CGROUP
        13:name=systemd:/docker-ce/docker/b15b85d19304436488a78d06afeb108d94b20bb6898d852b65cad51bd7dc9468
        12:pids:/docker-ce/docker/b15b85d19304436488a78d06afeb108d94b20bb6898d852b65cad51bd7dc9468
        11:hugetlb:/docker-ce/docker/b15b85d19304436488a78d06afeb108d94b20bb6898d852b65cad51bd7dc9468
        10:net_prio:/docker-ce/docker/b15b85d19304436488a78d06afeb108d94b20bb6898d852b65cad51bd7dc9468
        9:perf_event:/docker-ce/docker/b15b85d19304436488a78d06afeb108d94b20bb6898d852b65cad51bd7dc9468
        8:net_cls:/docker-ce/docker/b15b85d19304436488a78d06afeb108d94b20bb6898d852b65cad51bd7dc9468
        7:freezer:/docker-ce/docker/b15b85d19304436488a78d06afeb108d94b20bb6898d852b65cad51bd7dc9468
        6:devices:/docker-ce/docker/b15b85d19304436488a78d06afeb108d94b20bb6898d852b65cad51bd7dc9468
        5:memory:/docker-ce/docker/b15b85d19304436488a78d06afeb108d94b20bb6898d852b65cad51bd7dc9468
        4:blkio:/docker-ce/docker/b15b85d19304436488a78d06afeb108d94b20bb6898d852b65cad51bd7dc9468
        3:cpuacct:/docker-ce/docker/b15b85d19304436488a78d06afeb108d94b20bb6898d852b65cad51bd7dc9468
        2:cpu:/docker-ce/docker/b15b85d19304436488a78d06afeb108d94b20bb6898d852b65cad51bd7dc9468
        1:cpuset:/docker-ce/docker/b15b85d19304436488a78d06afeb108d94b20bb6898d852b65cad51bd7dc9468
      CGROUP
      allow(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return(self_cgroup)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("docker")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:docker]).to eq("guest")
    end

    # Relevant at least starting docker 1.6.2, kernel 4.0.5 & systemd 224-1.
    # Doi not exactly know which software/version really matters here.
    it "sets docker guest if /proc/self/cgroup exists and there are /system.slice/docker-<hexadecimal> mounts (systemd managed cgroup)" do
      self_cgroup = <<~CGROUP
        8:devices:/system.slice/docker-47341c91be8d491cb3b8a475ad5b4aef6e79bf728cbb351c384e4a6c410f172f.scope
        7:cpuset:/system.slice/docker-47341c91be8d491cb3b8a475ad5b4aef6e79bf728cbb351c384e4a6c410f172f.scope
        6:blkio:/system.slice/docker-47341c91be8d491cb3b8a475ad5b4aef6e79bf728cbb351c384e4a6c410f172f.scope
        5:freezer:/system.slice/docker-47341c91be8d491cb3b8a475ad5b4aef6e79bf728cbb351c384e4a6c410f172f.scope
        4:net_cls:/
        3:memory:/system.slice/docker-47341c91be8d491cb3b8a475ad5b4aef6e79bf728cbb351c384e4a6c410f172f.scope
        2:cpu,cpuacct:/system.slice/docker-47341c91be8d491cb3b8a475ad5b4aef6e79bf728cbb351c384e4a6c410f172f.scope
        1:name=systemd:/system.slice/docker-47341c91be8d491cb3b8a475ad5b4aef6e79bf728cbb351c384e4a6c410f172f.scope
      CGROUP
      allow(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return(self_cgroup)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("docker")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:docker]).to eq("guest")
    end

    it "sets docker guest if /proc/self/cgroup exists and there is a /system.slice/containerd.service mount" do
      self_cgroup = <<~CGROUP
        12:freezer:/actions_job/06f5c5298748c7418a34548cf0a2a5985b6064cc10cbc21fbaccb1d02242a89f
        11:perf_event:/actions_job/06f5c5298748c7418a34548cf0a2a5985b6064cc10cbc21fbaccb1d02242a89f
        10:net_cls,net_prio:/actions_job/06f5c5298748c7418a34548cf0a2a5985b6064cc10cbc21fbaccb1d02242a89f
        9:devices:/actions_job/06f5c5298748c7418a34548cf0a2a5985b6064cc10cbc21fbaccb1d02242a89f
        8:memory:/actions_job/06f5c5298748c7418a34548cf0a2a5985b6064cc10cbc21fbaccb1d02242a89f
        7:cpuset:/actions_job/06f5c5298748c7418a34548cf0a2a5985b6064cc10cbc21fbaccb1d02242a89f
        6:pids:/actions_job/06f5c5298748c7418a34548cf0a2a5985b6064cc10cbc21fbaccb1d02242a89f
        5:hugetlb:/actions_job/06f5c5298748c7418a34548cf0a2a5985b6064cc10cbc21fbaccb1d02242a89f
        4:cpu,cpuacct:/actions_job/06f5c5298748c7418a34548cf0a2a5985b6064cc10cbc21fbaccb1d02242a89f
        3:blkio:/actions_job/06f5c5298748c7418a34548cf0a2a5985b6064cc10cbc21fbaccb1d02242a89f
        2:rdma:/
        1:name=systemd:/actions_job/06f5c5298748c7418a34548cf0a2a5985b6064cc10cbc21fbaccb1d02242a89f
        0::/system.slice/containerd.service
      CGROUP
      allow(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return(self_cgroup)
      allow(plugin).to receive(:file_read).with("/proc/1/environ").and_return("")
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("docker")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:docker]).to eq("guest")
    end

    it "sets not set anything if /proc/self/cgroup exist and the cgroup is named arbitrarily, it isn't necessarily lxc." do
      self_cgroup = <<~CGROUP
        8:blkio:/Charlie
        7:net_cls:/Charlie
        6:freezer:/Charlie
        5:devices:/Charlie
        4:memory:/Charlie
        3:cpuacct:/Charlie
        2:cpu:/Charlie
        1:cpuset:/Charlie
      CGROUP
      allow(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return(self_cgroup)
      allow(plugin).to receive(:file_read).with("/proc/1/environ").and_return("")
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end

    context "when /proc/self/cgroup only has / mounts" do
      before do
        self_cgroup = <<~CGROUP
          8:blkio:/
          7:net_cls:/
          6:freezer:/
          5:devices:/
          4:memory:/
          3:cpuacct:/
          2:cpu:/
          1:cpuset:/
        CGROUP
        allow(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
        allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return(self_cgroup)
        allow(plugin).to receive(:file_read).with("/proc/1/environ").and_return("")
      end

      it "does not set docker guest" do
        plugin.run
        expect(plugin[:virtualization]).to eq({ "systems" => {} })
      end
    end

    # today's behavior: only the lxc host check keeps attributes already set
    it "replaces virtualization attributes already set if /.dockerenv exists" do
      allow(plugin).to receive(:file_exist?).with("/.dockerenv").and_return(true)
      plugin[:virtualization] = Mash.new
      plugin[:virtualization][:system] = "the cloud"
      plugin[:virtualization][:role] = "cumulonimbus"
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("docker")
      expect(plugin[:virtualization][:role]).to eq("guest")
    end

    it "does not set docker host if docker does not exist" do
      plugin.run
      expect(plugin[:virtualization][:system]).to be_nil
      expect(plugin[:virtualization][:role]).to be_nil
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end

    it "does not set virtualization if /proc/self/cgroup isn't there" do
      allow(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(false)
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end

    it "sets virtualization if /.dockerenv exists" do
      allow(plugin).to receive(:file_exist?).with("/.dockerenv").and_return(true)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("docker")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:docker]).to eq("guest")
    end

    it "sets virtualization if /.dockerenv exists even if /proc/self/cgroup exists" do
      allow(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return("")
      allow(plugin).to receive(:file_read).with("/proc/1/environ").and_return("")
      allow(plugin).to receive(:file_exist?).with("/.dockerenv").and_return(true)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("docker")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:docker]).to eq("guest")
    end

    it "does not set virtualization if /.dockerenv does not exist" do
      allow(plugin).to receive(:file_exist?).with("/.dockerenv").and_return(false)
      plugin.run
      expect(plugin[:virtualization]).to eq({ "systems" => {} })
    end

  end

  it "does not set virtualization if no tests match" do
    plugin.run
    expect(plugin[:virtualization]).to eq({ "systems" => {} })
  end

  describe "when on Apple's Virtualization.framework" do
    # values from an Apple Virtualization guest (Lima vz) running Debian 12
    it "sets apple guest from dmidecode data" do
      plugin[:dmi] = { system: { manufacturer: "Apple Inc.", product_name: "Apple Virtualization Generic Platform", version: "1" } }
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("apple")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:apple]).to eq("guest")
    end

    it "sets apple guest from sysfs when dmidecode data is missing" do
      plugin[:dmi] = {}
      { "sys_vendor" => "Apple Inc.\n", "product_name" => "Apple Virtualization Generic Platform\n", "product_version" => "1\n" }.each do |name, value|
        allow(plugin).to receive(:file_exist?).with("/sys/class/dmi/id/#{name}").and_return(true)
        allow(plugin).to receive(:file_read).with("/sys/class/dmi/id/#{name}").and_return(value)
      end
      plugin.run
      expect(plugin[:virtualization][:systems][:apple]).to eq("guest")
    end
  end

  describe "with DMI data only in sysfs" do
    # dmidecode needs root and is missing from many minimal images
    it "detects a VMware guest" do
      plugin[:dmi] = {}
      { "sys_vendor" => "VMware, Inc.\n", "product_name" => "VMware Virtual Platform\n", "product_version" => "None\n" }.each do |name, value|
        allow(plugin).to receive(:file_exist?).with("/sys/class/dmi/id/#{name}").and_return(true)
        allow(plugin).to receive(:file_read).with("/sys/class/dmi/id/#{name}").and_return(value)
      end
      plugin.run
      expect(plugin[:virtualization][:systems][:vmware]).to eq("guest")
    end
  end

  describe "when we are checking for a container from its root mount" do
    # root mount lines from containers on Debian 13 with Docker 29 and
    # containerd 2.4, cgroup v2: /proc/self/cgroup was "0::/" in both
    let(:docker_root) do
      "1692 1550 0:93 / / rw,relatime - overlay overlay rw,lowerdir=/var/lib/docker/overlay2/l/3YGK4M4VCLRAQVW4XNUZOOOLC7:/var/lib/docker/overlay2/l/6P2RZGEEZKXQKSLJ3LORUSJLAR,upperdir=/var/lib/docker/overlay2/77be25d9a07bcf04b9f6127b7a5fb12f87e7b1ae383b4793091903298d912c68/diff,workdir=/var/lib/docker/overlay2/77be25d9a07bcf04b9f6127b7a5fb12f87e7b1ae383b4793091903298d912c68/work,nouserxattr\n"
    end
    let(:containerd_root) do
      "1683 1503 0:93 / / rw,relatime - overlay overlay rw,lowerdir=/var/lib/containerd/io.containerd.snapshotter.v1.overlayfs/snapshots/1/fs,upperdir=/var/lib/containerd/io.containerd.snapshotter.v1.overlayfs/snapshots/5/fs,workdir=/var/lib/containerd/io.containerd.snapshotter.v1.overlayfs/snapshots/5/work,uuid=on,nouserxattr\n"
    end
    let(:other_mounts) { "1694 1692 0:146 / /proc rw,nosuid,nodev,noexec,relatime - proc proc rw\n" }

    before do
      allow(plugin).to receive(:file_exist?).with("/proc/self/cgroup").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/cgroup").and_return("0::/\n")
      allow(plugin).to receive(:file_read).with("/proc/1/environ").and_return("PATH=/usr/bin\u0000HOME=/root\u0000")
      allow(plugin).to receive(:file_exist?).with("/proc/self/mountinfo").and_return(true)
    end

    it "detects a docker container without /.dockerenv" do
      allow(plugin).to receive(:file_read).with("/proc/self/mountinfo").and_return(docker_root + other_mounts)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("docker")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:docker]).to eq("guest")
    end

    it "detects a containerd container" do
      allow(plugin).to receive(:file_read).with("/proc/self/mountinfo").and_return(containerd_root + other_mounts)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("containerd")
      expect(plugin[:virtualization][:role]).to eq("guest")
      expect(plugin[:virtualization][:systems][:containerd]).to eq("guest")
    end

    it "detects the container on top of a virtual machine" do
      plugin[:dmi] = { system: { manufacturer: "QEMU", product_name: "Standard PC (Q35 + ICH9, 2009)", version: "pc-q35-9.2" } }
      allow(plugin).to receive(:file_read).with("/proc/self/mountinfo").and_return(containerd_root)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("containerd")
      expect(plugin[:virtualization][:systems][:kvm]).to eq("guest")
      expect(plugin[:virtualization][:systems][:containerd]).to eq("guest")
    end

    it "keeps docker from /.dockerenv without adding another system" do
      allow(plugin).to receive(:file_exist?).with("/.dockerenv").and_return(true)
      allow(plugin).to receive(:file_read).with("/proc/self/mountinfo").and_return(containerd_root)
      plugin.run
      expect(plugin[:virtualization][:system]).to eq("docker")
      expect(plugin[:virtualization][:systems].keys).to eq(["docker"])
    end

    it "detects nothing on a host whose root isn't an overlay" do
      allow(plugin).to receive(:file_read).with("/proc/self/mountinfo")
        .and_return("29 1 259:2 / / rw,relatime shared:1 - ext4 /dev/nvme0n1p2 rw\n" + other_mounts)
      plugin.run
      expect(plugin[:virtualization][:systems]).to eq({})
    end

    it "detects nothing for an overlay root from elsewhere, such as a live image" do
      allow(plugin).to receive(:file_read).with("/proc/self/mountinfo")
        .and_return("25 1 0:30 / / rw,relatime - overlay overlay rw,lowerdir=/run/rootfsbase,upperdir=/run/overlayfs,workdir=/run/ovlwork\n")
      plugin.run
      expect(plugin[:virtualization][:systems]).to eq({})
    end
  end
end
