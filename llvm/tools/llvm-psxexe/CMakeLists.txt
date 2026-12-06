set(LLVM_LINK_COMPONENTS
  Object
  Support
  )

add_llvm_tool(llvm-psxexe
  llvm-psxexe.cpp
  )
