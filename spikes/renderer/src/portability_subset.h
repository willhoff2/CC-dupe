#pragma once

#include <vulkan/vulkan.h>

#include <string_view>

// Vulkan-Headers 1.4.370 deleted VK_KHR_portability_subset, but MoltenVK still advertises it.
// Field order is the extension's, and must stay so.
struct PortabilitySubsetFeatures {
	VkStructureType sType;
	void* pNext;
	VkBool32 constantAlphaColorBlendFactors;
	VkBool32 events;
	VkBool32 imageViewFormatReinterpretation;
	VkBool32 imageViewFormatSwizzle;
	VkBool32 imageView2DOn3DImage;
	VkBool32 multisampleArrayImage;
	VkBool32 mutableComparisonSamplers;
	VkBool32 pointPolygons;
	VkBool32 samplerMipLodBias;
	VkBool32 separateStencilMaskRef;
	VkBool32 shaderSampleRateInterpolationFunctions;
	VkBool32 tessellationIsolines;
	VkBool32 tessellationPointMode;
	VkBool32 triangleFans;
	VkBool32 vertexAttributeAccessBeyondStride;
};
constexpr VkStructureType kPortabilitySubsetFeaturesType =
    static_cast<VkStructureType>(1000163000); // VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PORTABILITY_SUBSET_FEATURES_KHR

// Validation layers from 1.4.370 on report this one extension as unknown when it is enabled.
constexpr bool Is_Unknown_Portability_Subset_Message(std::string_view message) {
	return message.find("unknown VkStructureType (1000163000)") != std::string_view::npos ||
	       message.find("VK_KHR_portability_subset is not a known extension string") !=
	           std::string_view::npos;
}
static_assert(!Is_Unknown_Portability_Subset_Message("unknown VkStructureType (1000163001)"));
static_assert(!Is_Unknown_Portability_Subset_Message("VK_KHR_other is not a known extension string"));
static_assert(!Is_Unknown_Portability_Subset_Message(
    "VK_KHR_portability_subset must be enabled when the device advertises it"));
