"""Tessellate STEP assemblies with Open CASCADE, keeping XCAF face colors."""
import sys
from OCP.BRepMesh import BRepMesh_IncrementalMesh
from OCP.IFSelect import IFSelect_RetDone
from OCP.Message import Message_ProgressRange
from OCP.RWGltf import RWGltf_CafWriter
from OCP.STEPCAFControl import STEPCAFControl_Reader
from OCP.TCollection import TCollection_ExtendedString, TCollection_AsciiString
from OCP.TColStd import TColStd_IndexedDataMapOfStringString
from OCP.TDF import TDF_LabelSequence
from OCP.TDocStd import TDocStd_Document
from OCP.XCAFDoc import XCAFDoc_DocumentTool

doc = TDocStd_Document(TCollection_ExtendedString("MDTV-XCAF"))
reader = STEPCAFControl_Reader()
reader.SetColorMode(True)
reader.SetNameMode(True)
if reader.ReadFile(sys.argv[1]) != IFSelect_RetDone or not reader.Transfer(doc):
    raise ValueError("Cannot read STEP")
tool = XCAFDoc_DocumentTool.ShapeTool_s(doc.Main())
roots = TDF_LabelSequence()
tool.GetFreeShapes(roots)
for i in range(1, roots.Length() + 1):
    BRepMesh_IncrementalMesh(tool.GetShape_s(roots.Value(i)), .08, False, .3, True)
writer = RWGltf_CafWriter(TCollection_AsciiString(sys.argv[2]), True)
if not writer.Perform(doc, TColStd_IndexedDataMapOfStringString(), Message_ProgressRange()):
    raise ValueError("STEP tessellation failed")
