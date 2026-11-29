// SPDX-License-Identifier: GPL-2.0
/*
 * Smart PC TA / SFH stubs for Talos kernels built without CONFIG_TEE /
 * CONFIG_AMD_SFH_HID. ACPI PMF static power sliders (platform_profile),
 * auto-mode, and CnQF remain fully active.
 */

#include <linux/errno.h>
#include "pmf.h"

int amd_pmf_init_smart_pc(struct amd_pmf_dev *dev)
{
	dev->smart_pc_enabled = false;
	return -ENODEV;
}

void amd_pmf_deinit_smart_pc(struct amd_pmf_dev *dev)
{
}

int amd_pmf_smartpc_apply_bios_output(struct amd_pmf_dev *dev, u32 val,
				      u32 preq, u32 idx)
{
	return -ENODEV;
}

void amd_pmf_populate_ta_inputs(struct amd_pmf_dev *dev,
				struct ta_pmf_enact_table *in)
{
}

void amd_pmf_dump_ta_inputs(struct amd_pmf_dev *dev,
			    struct ta_pmf_enact_table *in)
{
}

int amd_pmf_invoke_cmd_enact(struct amd_pmf_dev *dev)
{
	return -ENODEV;
}
