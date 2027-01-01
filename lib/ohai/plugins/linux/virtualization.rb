# frozen_string_literal: true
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

Ohai.plugin(:Virtualization) do
  provides "virtualization"
  depends "dmi"
  depends "cpu"
  require_relative "../../mixin/dmi_decode"
  include Ohai::Mixin::DmiDecode

  # The dmi attribute comes from dmidecode, which needs root and isn't
  # installed on many minimal images. The kernel exposes the same system
  # strings in sysfs, readable by any user.
  #
  # @return [String, nil]
  def dmi_sysfs_value(name)
    path = "/sys/class/dmi/id/#{name}"
    return nil unless file_exist?(path)

    value = file_read(path).strip
    value.empty? ? nil : value
  rescue SystemCallError
    nil
  end

  # Container runtimes keep a container's root filesystem layers under their
  # own directory, so an overlay root mount names the runtime even when there
  # is no other marker: with cgroup v2 and a private cgroup namespace
  # /proc/self/cgroup is just "0::/", and containerd (and so most Kubernetes
  # pods) creates no /.dockerenv.
  #
  # @return [String, nil] "docker" or "containerd"
  def container_from_root_mount
    return nil unless file_exist?("/proc/self/mountinfo")

    # the last "/" mount is the one in use when several are stacked
    root = file_read("/proc/self/mountinfo").lines.reverse.find { |line| line.split[4] == "/" }
    return nil unless root

    fstype, _source, options = root.split(" - ", 2)[1].to_s.split
    return nil unless fstype.to_s.include?("overlay")

    case options
    when %r{/var/lib/docker/} then "docker"
    when %r{/var/lib/containerd/} then "containerd"
    end
  end

  def lxc_version_exists?
    which("lxc-start")
  end

  def nova_exists?
    which("nova")
  end

  def docker_exists?
    which("docker")
  end

  def podman_exists?
    which("podman")
  end

  # PID 1's environment, which names the container manager (container=lxc
  # and so on). It is readable only by root, so it is empty otherwise.
  def init_environ
    @init_environ ||= begin
                        file_read("/proc/1/environ")
                      rescue SystemCallError => e
                        logger.trace("Plugin Virtualization: cannot read /proc/1/environ: #{e.message}")
                        ""
                      end
  end

  collect_data(:linux) do
    virtualization Mash.new unless virtualization
    virtualization[:systems] ||= Mash.new

    # Docker hosts
    if docker_exists?
      virtualization[:system] = "docker"
      virtualization[:role] = "host"
      virtualization[:systems][:docker] = "host"
    end

    # Podman hosts
    if podman_exists?
      virtualization[:system] = "podman"
      virtualization[:role] = "host"
      virtualization[:systems][:podman] = "host"
    end

    # Xen Notes:
    # - /proc/xen is an empty dir for EL6 + Linode Guests + Paravirt EC2 instances
    # - cpuid of guests, if we could get it, would also be a clue
    # - may be able to determine if under paravirt from /dev/xen/evtchn (See OHAI-253)
    # - Additional edge cases likely should not change the above assumptions
    #   but rather be additive - btm
    if file_exist?("/proc/xen")
      virtualization[:system] = "xen"
      # Assume guest
      virtualization[:role] = "guest"
      virtualization[:systems][:xen] = "guest"

      # This file should exist on most Xen systems, normally empty for guests
      if file_exist?("/proc/xen/capabilities")
        if /control_d/i.match?(file_read("/proc/xen/capabilities"))
          logger.trace("Plugin Virtualization: /proc/xen/capabilities contains control_d. Detecting as Xen host")
          virtualization[:role] = "host"
          virtualization[:systems][:xen] = "host"
        end
      end
    end

    # Without xenfs at /proc/xen, the kernel still reports Xen in
    # /sys/hypervisor/type (PV, PVH and HVM, x86 and arm64), and the
    # XENFEAT_dom0 feature bit (11, xen/include/public/features.h) marks the
    # control domain
    if !virtualization[:systems][:xen] && file_exist?("/sys/hypervisor/type") &&
        file_read("/sys/hypervisor/type").strip == "xen"
      features = file_exist?("/sys/hypervisor/properties/features") ? file_read("/sys/hypervisor/properties/features").strip.to_i(16) : 0
      role = (features & (1 << 11)) == 0 ? "guest" : "host"
      logger.trace("Plugin Virtualization: /sys/hypervisor/type is xen. Detecting as xen #{role}")
      virtualization[:system] = "xen"
      virtualization[:role] = role
      virtualization[:systems][:xen] = role
    end

    # Detect Virtualbox from kernel module
    if file_exist?("/proc/modules")
      modules = file_read("/proc/modules")
      if /^vboxdrv/.match?(modules)
        logger.trace("Plugin Virtualization: /proc/modules contains vboxdrv. Detecting as vbox host")
        virtualization[:system] = "vbox"
        virtualization[:role] = "host"
        virtualization[:systems][:vbox] = "host"
      elsif /^vboxguest/.match?(modules)
        logger.trace("Plugin Virtualization: /proc/modules contains vboxguest. Detecting as vbox guest")
        virtualization[:system] = "vbox"
        virtualization[:role] = "guest"
        virtualization[:systems][:vbox] = "guest"
      end
    end

    # if nova binary is present we're on an openstack host
    if nova_exists?
      logger.trace("Plugin Virtualization: nova command exists. Detecting as openstack host")
      virtualization[:system] = "openstack"
      virtualization[:role] = "host"
      virtualization[:systems][:openstack] = "host"
    end

    # Detect paravirt KVM/QEMU from cpuinfo, report as KVM
    if file_exist?("/proc/cpuinfo")
      if /QEMU Virtual CPU|Common KVM processor|Common 32-bit KVM processor/.match?(file_read("/proc/cpuinfo"))
        logger.trace("Plugin Virtualization: /proc/cpuinfo lists a KVM paravirt CPU string. Detecting as kvm guest")
        virtualization[:system] = "kvm"
        virtualization[:role] = "guest"
        virtualization[:systems][:kvm] = "guest"
      end
    end

    # Detect KVM systems via /sys
    # guests will have the hypervisor cpu feature that hosts don't have. The
    # kvm module also loads in a guest of another hypervisor that exposes
    # nested virtualization; that guest is a KVM host.
    if file_exist?("/sys/devices/virtual/misc/kvm")
      virtualization[:system] = "kvm"
      hypervisor_vendor = get_attribute(:cpu, :hypervisor_vendor)
      if file_read("/proc/cpuinfo").include?("hypervisor") && (hypervisor_vendor.nil? || hypervisor_vendor == "KVM")
        logger.trace("Plugin Virtualization: /sys/devices/virtual/misc/kvm present and /proc/cpuinfo lists the hypervisor feature. Detecting as kvm guest")
        virtualization[:role] = "guest"
        virtualization[:systems][:kvm] = "guest"
      else
        logger.trace("Plugin Virtualization: /sys/devices/virtual/misc/kvm present and /proc/cpuinfo does not list the hypervisor feature, or lscpu names #{hypervisor_vendor}. Detecting as kvm host")
        virtualization[:role] = "host"
        virtualization[:systems][:kvm] = "host"
      end
    elsif get_attribute(:cpu, :hypervisor_vendor)
      if get_attribute(:cpu, :hypervisor_vendor) == "KVM"
        virtualization[:system] = "kvm"
        if /(para|full)/.match?(get_attribute(:cpu, :virtualization_type))
          virtualization[:role] = "guest"
          virtualization[:systems][:kvm] = "guest"
        end
      end
    end

    # parse dmi to discover various virtualization guests
    # we do this *after* the kvm detection so that OpenStack isn't detected as KVM
    manufacturer = get_attribute(:dmi, :system, :manufacturer) || dmi_sysfs_value("sys_vendor")
    product_name = get_attribute(:dmi, :system, :product_name) || dmi_sysfs_value("product_name")
    version = get_attribute(:dmi, :system, :version) || dmi_sysfs_value("product_version")
    logger.trace("Looking up DMI data manufacturer: '#{manufacturer}' product_name: '#{product_name}' version: '#{version}'")
    guest = guest_from_dmi_data(manufacturer, product_name, version)
    if guest
      logger.trace("Plugin Virtualization: DMI data indicates #{guest} guest")
      virtualization[:system] = guest
      virtualization[:role] = "guest"
      virtualization[:systems][guest.to_sym] = "guest"
    end

    # Fall back to the device tree on architectures without DMI. A guest
    # found by any check above is more specific, so leave it alone.
    unless virtualization[:systems].value?("guest")
      dt_guest = guest_from_device_tree
      if dt_guest
        logger.trace("Plugin Virtualization: /proc/device-tree indicates #{dt_guest} guest")
        virtualization[:system] = dt_guest
        virtualization[:role] = "guest"
        virtualization[:systems][dt_guest.to_sym] = "guest"
      end
    end

    # Detect OpenVZ / Virtuozzo.
    # http://wiki.openvz.org/BC_proc_entries
    if file_exist?("/proc/bc/0")
      logger.trace("Plugin Virtualization: /proc/bc/0 exists. Detecting as openvz host")
      virtualization[:system] = "openvz"
      virtualization[:role] = "host"
      virtualization[:systems][:openvz] = "host"
    elsif file_exist?("/proc/vz")
      logger.trace("Plugin Virtualization: /proc/vz exists. Detecting as openvz guest")
      virtualization[:system] = "openvz"
      virtualization[:role] = "guest"
      virtualization[:systems][:openvz] = "guest"
    end

    # Detect Hyper-V guest and the hostname of the host
    if file_exist?("/var/lib/hyperv/.kvp_pool_3")
      logger.trace("Plugin Virtualization: /var/lib/hyperv/.kvp_pool_3 contains string indicating Hyper-V guest")
      data = file_read("/var/lib/hyperv/.kvp_pool_3")
      hyperv_host = data[/HostName(.*?)HostingSystemEditionId/, 1]
      virtualization[:system] = "hyperv"
      virtualization[:role] = "guest"
      virtualization[:systems][:hyperv] = "guest"
      # the pool may be empty or partly written
      virtualization[:hypervisor_host] = hyperv_host.scan(/[[:print:]]/).join.downcase if hyperv_host
    end

    # Detect Linux-VServer
    if file_exist?("/proc/self/status")
      proc_self_status = file_read("/proc/self/status")
      vxid = proc_self_status.match(/^(s_context|VxID):\s*(\d+)$/)
      if vxid && vxid[2]
        virtualization[:system] = "linux-vserver"
        if vxid[2] == "0"
          logger.trace("Plugin Virtualization: /proc/self/status contains 's_context' or 'VxID' with a value of 0. Detecting as linux-vserver host")
          virtualization[:role] = "host"
          virtualization[:systems]["linux-vserver"] = "host"
        else
          logger.trace("Plugin Virtualization: /proc/self/status contains 's_context' or 'VxID' with a non-0 value. Detecting as linux-vserver guest")
          virtualization[:role] = "guest"
          virtualization[:systems]["linux-vserver"] = "guest"
        end
      end
    end

    # Detect the Windows Subsystem for Linux from the kernel release, as
    # Microsoft documents: https://github.com/microsoft/WSL/issues/423#issuecomment-221627364
    # WSL 1 reports "Microsoft" (4.4.0-19041-Microsoft). WSL 2 runs
    # Microsoft's kernel in a Hyper-V utility VM, which reports "microsoft"
    # (4.19.104-microsoft-standard, 6.6.87.2-microsoft-standard-WSL2).
    # WSL also registers the WSLInterop binfmt handler, which still
    # identifies WSL 2 when it boots a custom kernel. This runs after the
    # VM checks, so WSL wins over the Hyper-V and KVM guest those see, and
    # before the container checks, so a container on WSL is still reported.
    if file_exist?("/proc/sys/kernel/osrelease")
      osrelease = file_read("/proc/sys/kernel/osrelease")
      wsl_version = if osrelease.include?("Microsoft")
                      1
                    elsif /microsoft|WSL/.match?(osrelease)
                      2
                    end
    end
    if wsl_version.nil? && file_exist?("/proc/sys/fs/binfmt_misc/WSLInterop")
      wsl_version = 2 # WSL 1 always reports its "Microsoft" kernel release
    end
    if wsl_version
      logger.trace("Plugin Virtualization: kernel release or WSLInterop indicates WSL #{wsl_version}. Detecting as wsl guest")
      virtualization[:system] = "wsl"
      virtualization[:role] = "guest"
      virtualization[:systems][:wsl] = "guest"
      # WSL 2 distributions run inside a Hyper-V utility VM. This matches
      # systemd-detect-virt, which reports "wsl" and, with --vm, "microsoft".
      virtualization[:systems][:hyperv] = "guest" if wsl_version == 2
    end

    # Detect LXC/Docker/Nspawn
    #
    # /proc/self/cgroup will look like this inside a docker container:
    # <index #>:<subsystem>:/lxc/<hexadecimal container id>
    #
    # /proc/self/cgroup could have a name including alpha/digit/dashes
    # <index #>:<subsystem>:/lxc/<named container id>
    #
    # /proc/self/cgroup could have a non-lxc cgroup name indicating other uses
    # of cgroups.  This is probably not LXC/Docker.
    # <index #>:<subsystem>:/Charlie
    #
    # A host which supports cgroups, and has capacity to host lxc containers,
    # will show the subsystems and root (/) namespace.
    # <index #>:<subsystem>:/
    #
    # Full notes, https://tickets.opscode.com/browse/OHAI-551
    # Kernel docs, https://web.archive.org/web/20100514070914/http://www.kernel.org/doc/Documentation/cgroups/
    if file_exist?("/proc/self/cgroup")
      cgroup_content = file_read("/proc/self/cgroup")
      # These two REs catch many different examples. Here's a specific one
      # from when it is docker and there is no subsystem name.
      # https://rubular.com/r/dV13hiU9KxmiWB
      if cgroup_content =~ %r{^\d+:[^:]*:/(lxc|docker)/.+$} ||
          cgroup_content =~ %r{^\d+:[^:]*:/[^/]+/(lxc|docker)-?.+$}
        logger.trace("Plugin Virtualization: /proc/self/cgroup indicates #{$1} container. Detecting as #{$1} guest")
        virtualization[:system] = $1
        virtualization[:role] = "guest"
        virtualization[:systems][$1.to_sym] = "guest"
      elsif init_environ.include?("container=lxc")
        logger.trace("Plugin Virtualization: /proc/1/environ indicates lxc container. Detecting as lxc guest")
        virtualization[:system] = "lxc"
        virtualization[:role] = "guest"
        virtualization[:systems][:lxc] = "guest"
      elsif init_environ.include?("container=systemd-nspawn")
        logger.trace("Plugin Virtualization: /proc/1/environ indicates nspawn container. Detecting as nspawn guest")
        virtualization[:system] = "nspawn"
        virtualization[:role] = "guest"
        virtualization[:systems][:nspawn] = "guest"
      elsif init_environ.include?("container=podman")
        logger.trace("Plugin Virtualization: /proc/1/environ indicates podman container. Detecting as podman guest")
        virtualization[:system] = "podman"
        virtualization[:role] = "guest"
        virtualization[:systems][:podman] = "guest"
      # Detect any containers that appear to be using docker such as those running on Github Actions virtual machines
      # but aren't triggered by the cgroup regex above. It's pretty safe to assume if the cgroup contains containerd,
      # it's likely using docker.
      # https://rubular.com/r/qhSmV113cPmEBT
      elsif %r{^\d+:[^:]*:/[^/]+/(containerd)-?.+$}.match?(cgroup_content)
        logger.trace("Plugin Virtualization: /proc/self/cgroup indicates docker container. Detecting as docker guest")
        virtualization[:system] = "docker"
        virtualization[:role] = "guest"
        virtualization[:systems][:docker] = "guest"
      elsif lxc_version_exists? && file_read("/proc/self/cgroup") =~ %r{\d:[^:]+:/$}
        # lxc-start shouldn't be installed by default
        # Even so, it is likely we are on an LXC capable host that is not being used as such
        # So we're cautious here to not overwrite other existing values (OHAI-573)
        unless virtualization[:system] && virtualization[:role]
          logger.trace("Plugin Virtualization: /proc/self/cgroup and lxc-start command exist. Detecting as lxc host")
          virtualization[:system] = "lxc"
          virtualization[:role] = "host"
          virtualization[:systems][:lxc] = "host"
        end
        # In general, the 'systems' framework from OHAI-182 is less susceptible to conflicts
        # But, this could overwrite virtualization[:systems][:lxc] = "guest"
        # If so, we may need to look further for a differentiator (OHAI-573)
        virtualization[:systems][:lxc] = "host"
      end
    end

    # regardless of what we found above, if we're a docker container inside
    # of the above, lets report as a docker container
    if file_exist?("/.dockerenv")
      logger.trace("Plugin Virtualization: .dockerenv exists. Detecting as docker guest")
      virtualization[:system] = "docker"
      virtualization[:role] = "guest"
      virtualization[:systems][:docker] = "guest"
    end

    # containers none of the checks above recognized
    unless %w{docker podman lxc lxd nspawn containerd}.any? { |s| virtualization[:systems][s] == "guest" }
      if (runtime = container_from_root_mount)
        logger.trace("Plugin Virtualization: the root filesystem is a #{runtime} overlay. Detecting as #{runtime} guest")
        virtualization[:system] = runtime
        virtualization[:role] = "guest"
        virtualization[:systems][runtime.to_sym] = "guest"
      end
    end

    # Detect LXD
    # See https://github.com/lxc/lxd/blob/master/doc/dev-lxd.md
    if file_exist?("/dev/lxd/sock")
      logger.trace("Plugin Virtualization: /dev/lxd/sock exists. Detecting as lxd guest")
      virtualization[:system] = "lxd"
      virtualization[:role] = "guest"
      virtualization[:systems][:lxd] = "guest"
    else
      # 'How' LXD is installed dictates the runtime data location
      #
      # Installations of LXD from a .deb (Ubuntu's main and backports repos) utilize '/var/lib/lxd/' for runtime data
      #   - used by stable releases 2.0.x in trusty/xenial, and 3.0.x in bionic
      #   - xenial-backports includes versions 2.1 through 2.21
      #
      # Snap based installations utilize '/var/snap/lxd/common/lxd/'
      #   - includes all future releases starting with 2.21, and will be the only source of 3.1+ feature releases post-bionic
      ["/var/lib/lxd/devlxd", "/var/snap/lxd/common/lxd/devlxd"].each do |devlxd|
        if file_exist?(devlxd)
          logger.trace("Plugin Virtualization: #{devlxd} exists. Detecting as lxd host")
          virtualization[:system] = "lxd"
          virtualization[:role] = "host"
          virtualization[:systems][:lxd] = "host"
          break
        end
      end
    end

    # Nothing above named the hypervisor or container manager. Still report
    # that there is one, under the names systemd-detect-virt uses for an
    # unknown one. This runs last so any specific result wins.
    unless virtualization[:systems].value?("guest")
      # SMBIOS marks a virtual machine with bit 4 of the BIOS Characteristics
      # Extension Byte 2, which dmidecode prints as "System is a virtual
      # machine". Without dmidecode, read the bit the way systemd's
      # detect_vm_smbios() does. Both need root.
      bios_records = get_attribute(:dmi, :bios, :all_records) || []
      smbios_vm = bios_records.any? do |record|
        record[:Characteristics].respond_to?(:key?) && record[:Characteristics].key?("System is a virtual machine")
      end
      if bios_records.empty? && file_exist?("/sys/firmware/dmi/entries/0-0/raw")
        begin
          # byte 1 is the structure length; Extension Byte 2 is byte 0x13
          raw = file_read("/sys/firmware/dmi/entries/0-0/raw").bytes
          smbios_vm = raw.length >= 20 && raw[1] >= 20 && raw[19].anybits?(0x10)
        rescue SystemCallError
          logger.trace("Plugin Virtualization: cannot read /sys/firmware/dmi/entries/0-0/raw without root")
        end
      end

      # The initial PID namespace has a fixed inode since Linux 3.8,
      # PROC_PID_INIT_INO (0xEFFFFFFC) in include/linux/proc_ns.h, so any other
      # inode means a container. This is systemd's last container check too.
      pid_namespace = begin
                        File.readlink("/proc/self/ns/pid")
                      rescue SystemCallError
                        nil
                      end
      pid_namespace_inode = pid_namespace.to_s[/\Apid:\[(\d+)\]\z/, 1]
      in_container = pid_namespace_inode && pid_namespace_inode.to_i != 0xEFFFFFFC

      if smbios_vm
        logger.trace("Plugin Virtualization: SMBIOS marks this system as a virtual machine. Detecting as vm-other guest")
        virtualization[:system] = "vm-other"
        virtualization[:role] = "guest"
        virtualization[:systems]["vm-other"] = "guest"
      end

      if in_container
        logger.trace("Plugin Virtualization: #{pid_namespace} is not the initial PID namespace. Detecting as container-other guest")
        virtualization[:system] = "container-other"
        virtualization[:role] = "guest"
        virtualization[:systems]["container-other"] = "guest"
      end
    end
  end

  # arm64, ppc64le and riscv64 VMs often have no DMI data and no hypervisor
  # CPUID leaf, but the device tree the hypervisor hands the guest names it.
  # These are the checks systemd's detect_vm_device_tree() makes. Device tree
  # string properties are lists of NUL-terminated strings.
  #
  # @return [String, nil] the guest system, or nil if the device tree names none
  def guest_from_device_tree
    return nil unless file_exist?("/proc/device-tree")

    if file_exist?("/proc/device-tree/hypervisor/compatible")
      compatible = file_read("/proc/device-tree/hypervisor/compatible").split("\0")
      return "kvm" if compatible.include?("linux,kvm") # QEMU adds this node to pseries guests under KVM
      return "xen" if compatible.any? { |c| c.include?("xen") }
      return "vmware" if compatible.any? { |c| c.include?("vmware") }

      return "vm-other"
    end

    # QEMU's arm and riscv virt machines add a fw-cfg node. Ohai reports QEMU
    # guests as kvm.
    return "kvm" if dir_glob("/proc/device-tree/*").any? { |node| File.basename(node).include?("fw-cfg") }

    return nil unless file_exist?("/proc/device-tree/compatible")

    case file_read("/proc/device-tree/compatible").split("\0").first
    when "qemu,pseries" # QEMU's pseries machine without KVM, so without the node above
      "kvm"
    when "linux,dummy-virt" # a virt machine without fw-cfg, such as kvmtool
      "vm-other"
    end
  end
end
